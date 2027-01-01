import SwiftUI

/// Light or dark for the whole app, in Kiosk & Display. `.automatic` is light
/// from sunrise to sunset and dark at night (`Daylight`), switched by Airlie Home. The solid widget cards (Calendar, Reminders,
/// Timers) are white in light and black in dark, and black at night either way.
enum AppearanceChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// The color scheme to ask for, with the sun up or not.
    func colorScheme(isDaylight: Bool) -> ColorScheme {
        switch self {
        case .automatic: isDaylight ? .light : .dark
        case .light: .light
        case .dark: .dark
        }
    }

    /// Cycles between dark mode, light mode, and automatic.
    var next: AppearanceChoice {
        switch self {
        case .dark: .light
        case .light: .automatic
        case .automatic: .dark
        }
    }

    /// Short label for compact controls such as Control Center.
    var shortTitle: String {
        switch self {
        case .automatic: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// SF Symbol representing this appearance state.
    var systemImage: String {
        switch self {
        case .automatic: "sun.horizon.fill"
        case .light: "sun.max.fill"
        case .dark: "circle.lefthalf.filled"
        }
    }
}
