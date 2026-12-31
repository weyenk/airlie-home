import Foundation
import HomePadCore

/// Screen brightness (0 to 1) for each display condition.
struct BrightnessLevels: Codable, Equatable, Sendable {
    var active: Double = 0.8
    var ambient: Double = 0.55
    var dimmed: Double = 0.2
    var night: Double = 0.03
    var sleeping: Double = 0

    static let standard = BrightnessLevels()

    subscript(condition: DisplayCondition) -> Double {
        get {
            switch condition {
            case .active: active
            case .ambient: ambient
            case .dimmed: dimmed
            case .night: night
            case .sleeping: sleeping
            }
        }
        set {
            switch condition {
            case .active: active = newValue
            case .ambient: ambient = newValue
            case .dimmed: dimmed = newValue
            case .night: night = newValue
            case .sleeping: sleeping = newValue
            }
        }
    }

    /// The brightness to ramp to for a kiosk state, with Airlie Home's own levels.
    /// - Parameters:
    ///   - state: Current kiosk state.
    ///   - roomLux: The room's light with Airlie Home's auto-brightness, nil with
    ///     fixed levels. In use and on the face the screen then takes
    ///     `AutoBrightnessCurve`'s level, and with nobody nearby the same level
    ///     scaled by Nobody Nearby over In Use. Night and sleep keep their own.
    ///   - autoLevel: The curve's baseline (`ShellSettings.autoBrightnessLevel`).
    ///   - cap: Upper limit, lowered when the iPad runs hot.
    func target(for state: KioskState, roomLux: Double?, autoLevel: Double = 1, cap: Double = 1) -> Double {
        var level = self[state.condition]
        if let roomLux {
            let auto = AutoBrightnessCurve.level(lux: roomLux, baseline: autoLevel)
            switch state.condition {
            case .active, .ambient: level = auto
            case .dimmed: level = auto * dimmedShare
            case .night, .sleeping: break
            }
        }
        if state.condition == .night && state.isInteracting {
            // Someone is using the screen at night: a little brighter, still gentle.
            level = min(1, level + 0.12)
        }
        return min(max(level, 0), cap, 1)
    }

    /// Nobody Nearby relative to In Use, for the auto-brightness modes.
    var dimmedShare: Double {
        active > 0 ? dimmed / active : 0.25
    }
}
