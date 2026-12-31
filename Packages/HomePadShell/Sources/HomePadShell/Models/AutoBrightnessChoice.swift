/// Who sets the screen's brightness for the room's light, in Kiosk & Display
/// and Control Center. Either way Airlie Home dims it for nobody nearby, night and
/// sleep.
enum AutoBrightnessChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Airlie Home measures the room with the front camera (`AutoBrightnessCurve`).
    case homePad
    /// iPadOS auto-brightness, with its own light sensor.
    case iPad
    /// Airlie Home's fixed level for each display condition.
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .homePad: "Airlie Home"
        case .iPad: "iPad"
        case .off: "Off"
        }
    }

    /// SF Symbol for the Control Center button.
    var systemImage: String {
        switch self {
        case .homePad: "sun.max.fill"
        case .iPad: "ipad.landscape"
        case .off: "sun.min"
        }
    }

    /// The Control Center button cycles Airlie Home, iPad, Off.
    var next: AutoBrightnessChoice {
        switch self {
        case .homePad: .iPad
        case .iPad: .off
        case .off: .homePad
        }
    }
}
