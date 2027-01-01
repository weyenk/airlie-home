import Foundation
import HomePadCore

/// Day or night for the Automatic appearance: light from sunrise to sunset and
/// dark at night, as iPadOS's Automatic does. Airlie Home switches right away.
/// iPadOS is widely reported to hold the switch while the screen stays on,
/// until the iPad locks or its screen goes off, and an always-on Airlie Home
/// never does either.
enum Daylight {
    /// The hours when the weather has no sun times.
    static let fallbackHours = 7..<19

    /// Whether the sun is up at `now`, from the weather's sunrise and sunset.
    /// The forecast carries one day's times, so they are moved to `now`'s day:
    /// yesterday's still work after midnight until the forecast refreshes.
    static func isDay(at now: Date, weather: WeatherSnapshot?, calendar: Calendar = .current) -> Bool {
        if let sunrise = weather?.sunrise, let sunset = weather?.sunset,
           let rise = movedToDay(of: now, sunrise, calendar: calendar),
           let set = movedToDay(of: now, sunset, calendar: calendar) {
            return now >= rise && now < set
        }
        return fallbackHours.contains(calendar.component(.hour, from: now))
    }

    private static func movedToDay(of now: Date, _ time: Date, calendar: Calendar) -> Date? {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: time), to: calendar.startOfDay(for: now)).day ?? 0
        return calendar.date(byAdding: .day, value: days, to: time)
    }
}
