import Foundation
import HomePadCore

/// The kiosk's screen brightness, set by the Auto-Brightness choice.
///
/// - Airlie Home: in use and on the face, the level for the room's light from
///   `AutoBrightnessCurve`, which the brightness slider raises or lowers. Airlie Home holds
///   that level: a change from outside, such as iPadOS auto-brightness left on,
///   is ramped back.
/// - Off: Airlie Home's own level for each display condition.
/// - iPad: iPadOS auto-brightness drives the screen in use and on the face, and
///   Airlie Home only dims below the system's level for nobody nearby, night and
///   sleep, and hands that level back afterwards.
///
/// Airlie Home's levels ramp to each condition and follow the room calmly
/// (`BrightnessStabilizer`). A level picked by hand in Control Center holds
/// until the display condition changes.
@MainActor
final class KioskBrightness {
    private let ramp: BrightnessRamp
    private let dependencies: KioskDependencies
    private var stabilizer = BrightnessStabilizer()
    /// The system's brightness when Airlie Home started dimming, handed back on wake.
    private var systemLevelBeforeDimming: Double?
    private var manual: (value: Double, condition: DisplayCondition)?
    /// The choice at the last update, so a new one applies at once.
    private var choice: AutoBrightnessChoice?
    /// When Airlie Home took over the screen, for `startupWait`.
    private var startedAt: Date?
    /// The room's last light reading, kept through camera gaps (`roomLightMemory`).
    private var lastRoomLux: (lux: Double, at: Date)?
    /// Holding the screen as it is until the first room reading.
    private var isWaitingForRoomLight = false

    /// How long Airlie Home's auto-brightness waits for the camera's first room
    /// reading after taking over, keeping the screen as it is. The reading
    /// comes about 6 s after launch (the camera starts, then settles 2 s).
    /// With the fixed In Use level meanwhile, the screen started at 80% and
    /// slowly ramped down to the room's level once the reading came.
    static let startupWait: TimeInterval = 20
    /// How long the last room reading counts while presence has none: the
    /// camera stops while Airlie Home is inactive or another feature holds it
    /// (Mirror, the camera apps), and presence forgets its reading then.
    static let roomLightMemory: TimeInterval = 30 * 60

    init(dependencies: KioskDependencies) {
        self.dependencies = dependencies
        ramp = BrightnessRamp(control: dependencies.brightness)
    }

    /// Brightness right now, for sliders.
    var current: Double { ramp.current }

    /// Remembers the brightness the user had before Airlie Home took over.
    func takeOver() {
        ramp.saveUserBrightness()
        startedAt = dependencies.clock()
    }

    /// Puts the user's brightness back (Airlie Home went to the background).
    func handBack() {
        ramp.restoreUserBrightness()
    }

    /// A level picked by hand. It holds until the condition changes.
    func setManual(_ value: Double, condition: DisplayCondition) {
        manual = (value, condition)
        ramp.ramp(to: value, duration: 0)
    }

    /// Once the slider is let go with Airlie Home's auto-brightness on, the whole
    /// curve moves to the level picked, as on Windows: it is raised or lowered
    /// at every light level, not only this one. Only in use and on the face,
    /// where the curve applies unscaled.
    func learnManual(state: KioskState, presence snapshot: PresenceSnapshot, settings: SettingsStore) {
        guard let manual, manual.condition == state.condition,
              settings[ShellSettings.autoBrightness] == .homePad,
              state.condition == .active || state.condition == .ambient,
              let lux = snapshot.ambientLux else { return }
        let level = AutoBrightnessCurve.baseline(learnedFrom: manual.value, lux: lux,
                                                 current: settings[ShellSettings.autoBrightnessLevel])
        settings[ShellSettings.autoBrightnessLevel] = level
        Self.trace.log(String(format: "brightness %.2f picked by hand at %.0f lux, curve level now %.2f",
                              manual.value, lux, level))
    }

    /// Ramps toward the brightness for the kiosk state and the room's light.
    func update(for state: KioskState, presence snapshot: PresenceSnapshot, settings: SettingsStore, cap: Double) {
        if let manual, manual.condition == state.condition { return }
        if manual != nil {
            manual = nil
            stabilizer.reset()
        }
        let choice = settings[ShellSettings.autoBrightness]
        if choice != self.choice {
            self.choice = choice
            stabilizer.reset()
        }
        let levels = settings[ShellSettings.brightnessLevels]
        if choice == .iPad {
            followSystemBrightness(state, levels: levels, cap: cap)
            return
        }
        systemLevelBeforeDimming = nil
        let now = dependencies.clock()
        let lux = choice == .homePad ? roomLux(snapshot, now: now) : nil
        if choice == .homePad, lux == nil, state.condition != .night, state.condition != .sleeping,
           let startedAt, now.timeIntervalSince(startedAt) < Self.startupWait {
            // Keep the screen as it is until the camera reads the room. After a
            // relaunch that is Airlie Home's own level, which iPadOS keeps.
            isWaitingForRoomLight = true
            return
        }
        // The first reading goes straight to its level, as a wake does.
        let isFirstReading = isWaitingForRoomLight
        if isWaitingForRoomLight {
            isWaitingForRoomLight = false
            stabilizer.reset()
        }
        let target = levels.target(for: state, roomLux: lux, autoLevel: settings[ShellSettings.autoBrightnessLevel], cap: cap)
        let rounded = (target * 100).rounded() / 100
        switch stabilizer.update(target: rounded, condition: state.condition, now: now) {
        case .none:
            if choice == .homePad { ramp.holdTarget(duration: dependencies.roomLightDuration) }
            return
        case .condition(let value):
            let duration = value > ramp.current || isFirstReading ? dependencies.brightenDuration : dependencies.darkenDuration
            ramp.ramp(to: value, duration: duration)
            traceLevel(value, state: state, lux: lux)
        case .roomLight(let value):
            // Following the room is gradual, so nobody notices the change happening.
            ramp.ramp(to: value, duration: dependencies.roomLightDuration)
            traceLevel(value, state: state, lux: lux)
        }
    }

    /// The room's light: presence's reading, or the last one within `roomLightMemory`.
    private func roomLux(_ snapshot: PresenceSnapshot, now: Date) -> Double? {
        if let lux = snapshot.ambientLux {
            lastRoomLux = (lux, now)
            return lux
        }
        guard let last = lastRoomLux, now.timeIntervalSince(last.at) < Self.roomLightMemory else { return nil }
        return last.lux
    }

    private func traceLevel(_ value: Double, state: KioskState, lux: Double?) {
        guard Self.trace.isEnabled else { return }
        let light = lux.map { String(format: "room %.0f lux", $0) } ?? "fixed level"
        Self.trace.log(String(format: "brightness %.2f", value) + " for \(state.condition) from " + light)
    }

    /// The kiosk trace (`-HomePadPresenceTrace YES`).
    private static var trace: DebugTrace { KioskController.trace }

    /// iPadOS auto-brightness drives the screen while it is in use or showing the
    /// face. Airlie Home only lowers it for nobody nearby, night and sleep, relative to
    /// the level the system had chosen, and gives that level back afterwards.
    private func followSystemBrightness(_ state: KioskState, levels: BrightnessLevels, cap: Double) {
        switch state.condition {
        case .active, .ambient:
            guard let level = systemLevelBeforeDimming else { return }
            systemLevelBeforeDimming = nil
            ramp.ramp(to: level, duration: dependencies.brightenDuration)
        case .dimmed, .night, .sleeping:
            let base = systemLevelBeforeDimming ?? ramp.current
            if systemLevelBeforeDimming == nil { systemLevelBeforeDimming = base }
            ramp.ramp(to: Self.dimmedLevel(for: state, base: base, levels: levels, cap: cap),
                      duration: dependencies.darkenDuration)
        }
    }

    /// How far to dim below the system's level for a condition. Never brighter than the system.
    nonisolated static func dimmedLevel(for state: KioskState, base: Double, levels: BrightnessLevels, cap: Double = 1) -> Double {
        let level: Double
        switch state.condition {
        case .dimmed:
            // The Nobody Nearby slider is relative to In Use, applied to the system's level.
            level = base * (levels.active > 0 ? levels.dimmed / levels.active : 0.25)
        case .night:
            level = levels.night + (state.isInteracting ? 0.12 : 0)
        case .sleeping:
            level = 0
        case .active, .ambient:
            level = base
        }
        return (min(max(level, 0), base, cap) * 100).rounded() / 100
    }
}
