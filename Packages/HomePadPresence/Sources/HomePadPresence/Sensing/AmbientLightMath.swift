import Foundation
import HomePadCore

/// Turns camera exposure metadata into an approximate lux value and a room
/// lighting bucket for night mode and brightness.
enum AmbientLightMath {
    /// Approximate scene illuminance from the EXIF APEX BrightnessValue (Bv).
    ///
    /// An incident light meter reads lux = 2.5 * 2^EV, with EV at ISO 100.
    /// APEX defines EV = Bv + Sv, and Sv is 5 at ISO 100, so lux is
    /// 2.5 * 2^(Bv + 5), about 80 * 2^Bv. Reading Bv as if it were EV made
    /// every room 32 times darker than it was: in weeks of traces neither iPad
    /// ever read a room as normally lit.
    static func lux(brightnessValue: Double) -> Double {
        2.5 * pow(2, brightnessValue + 5)
    }

    /// Rough lux from ARKit's `ambientIntensity` (1000 means neutral indoor light).
    static func lux(arkitAmbientIntensity intensity: Double) -> Double {
        max(0, intensity) / 4
    }

    /// Seconds after a session's first frame before its light counts.
    static let settlingSeconds = 2.0

    /// The room's light from one frame, or nil when the frame cannot tell.
    ///
    /// The frames of a session's first `settlingSeconds` cannot. They carry
    /// the exposure the camera started with, before auto exposure settles:
    /// 283 lux in a dim room whose later frames read 15, for up to 1.5 s at
    /// 2 fps. Taken as a reading in a dark room, it sent the scan from depth
    /// to the front camera, which read the dark and sent it back, so neither
    /// stayed long enough to see anyone.
    static func roomLux(brightnessValue: Double?, arkitAmbientIntensity: Double?, secondsSinceFirstFrame: Double) -> Double? {
        guard secondsSinceFirstFrame >= settlingSeconds else { return nil }
        return brightnessValue.map(lux(brightnessValue:)) ?? arkitAmbientIntensity.map(lux(arkitAmbientIntensity:))
    }

    /// Bucket boundaries in lux: dark, dim, normal, bright.
    static let darkBelow = 5.0
    static let dimBelow = 50.0
    static let brightAbove = 1000.0

    static func level(lux: Double) -> AmbientLight {
        switch lux {
        case ..<darkBelow: .dark
        case ..<dimBelow: .dim
        case ..<brightAbove: .normal
        default: .bright
        }
    }

    /// Like `level(lux:)` but only leaves `current` once lux is clearly past the
    /// boundary (a factor of `ratio`), so a lamp flicker does not toggle night mode.
    static func level(lux: Double, current: AmbientLight?, ratio: Double = 1.4) -> AmbientLight {
        let candidate = level(lux: lux)
        guard let current, candidate != current else { return candidate }
        let brighter = rank(candidate) > rank(current)
        let check = brighter ? lux / ratio : lux * ratio
        return level(lux: check) == candidate ? candidate : current
    }

    private static func rank(_ light: AmbientLight) -> Int {
        switch light {
        case .dark: 0
        case .dim: 1
        case .normal: 2
        case .bright: 3
        }
    }

    /// Exponential smoothing in the log domain over time. `timeConstant` is how
    /// many seconds the estimate takes to move about two thirds of the way to a
    /// new light level, so one noisy frame barely moves it.
    static func smoothed(lux: Double, previous: Double?, elapsed: TimeInterval, timeConstant: TimeInterval) -> Double {
        guard let previous, previous >= 0 else { return max(lux, 0) }
        let alpha = 1 - exp(-max(elapsed, 0) / max(timeConstant, 0.001))
        let current = log10(max(lux, 0) + 1)
        let last = log10(previous + 1)
        return pow(10, last + (current - last) * alpha) - 1
    }

    /// Seconds to settle on a new light level, or nil to hold it. A face
    /// close to the camera fills the frame. Face tracking then exposes for the
    /// face, which read 25 to 67 lux in a room the front camera read at 104
    /// (11-inch, Nov 13), and the face reflects the screen's own light. So with
    /// someone that close only a light switched on or off moves the estimate
    /// (`RoomLightEstimate`), and it settles on the room once they step back.
    static func timeConstant(for proximity: ProximityLevel) -> TimeInterval? {
        switch proximity {
        case .near: nil
        case .mid: 20
        case .far, .nobody: 8
        }
    }
}

/// The room's light for auto-brightness, from each frame's reading.
///
/// Small changes settle slowly (`AmbientLightMath.timeConstant(for:)`), and not
/// at all while someone is close. A light switched on or off is taken at once:
/// readings at least `switchRatio` brighter or darker than the estimate for
/// `switchSeconds` replace it with their median, as iPadOS follows a lamp
/// within seconds. A hand over the camera for a moment does not count.
struct RoomLightEstimate: Sendable {
    static let switchRatio = 5.0
    static let switchSeconds: TimeInterval = 2
    /// After a gap this long, the next reading starts the estimate afresh.
    static let staleAfter: TimeInterval = 5 * 60

    private(set) var lux: Double?
    private var lastReading: Date?
    /// Readings past `switchRatio` from the estimate, all the same way, and since when.
    private var switched: (since: Date, brighter: Bool, readings: [Double])?

    /// Notes one frame's reading and returns the new estimate.
    mutating func note(_ reading: Double, at now: Date, proximity: ProximityLevel) -> Double {
        let elapsed = lastReading.map { now.timeIntervalSince($0) } ?? .infinity
        lastReading = now
        guard let current = lux, elapsed < Self.staleAfter else {
            lux = max(reading, 0)
            switched = nil
            return lux ?? 0
        }
        let ratio = (max(reading, 0) + 1) / (current + 1)
        guard ratio < Self.switchRatio, ratio > 1 / Self.switchRatio else {
            let brighter = ratio > 1
            if switched == nil || switched?.brighter != brighter {
                switched = (now, brighter, [])
            }
            switched?.readings.append(reading)
            if let switched, now.timeIntervalSince(switched.since) >= Self.switchSeconds {
                let sorted = switched.readings.sorted()
                lux = sorted[sorted.count / 2]
                self.switched = nil
            }
            return lux ?? current
        }
        switched = nil
        guard let timeConstant = AmbientLightMath.timeConstant(for: proximity) else { return current }
        let smoothed = AmbientLightMath.smoothed(lux: reading, previous: current, elapsed: elapsed, timeConstant: timeConstant)
        lux = smoothed
        return smoothed
    }
}
