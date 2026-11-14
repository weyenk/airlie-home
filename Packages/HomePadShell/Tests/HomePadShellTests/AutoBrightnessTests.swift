import Foundation
import HomePadCore
import SwiftUI
import Testing
@testable import HomePadShell

@Suite struct AutoBrightnessTests {
    @Test func curveGoesThroughMicrosoftsBuckets() {
        // Each bucket's share at the middle of its lux range on a log scale.
        #expect(abs(AutoBrightnessCurve.level(lux: (15.0 * 100).squareRoot()) - 0.40) < 0.001)
        #expect(abs(AutoBrightnessCurve.level(lux: (60.0 * 300).squareRoot()) - 0.55) < 0.001)
        let samples = [0.0, 1, 10, 100, 1_000, 10_000].map { AutoBrightnessCurve.level(lux: $0) }
        #expect(samples == samples.sorted())
        #expect(samples.first == 0.10)
        #expect(samples.last == 1)
    }

    @Test func theLevelMovesTheWholeCurve() {
        // Lowered to 80%: a lit room and a dark one both get 80% of the standard.
        #expect(abs(AutoBrightnessCurve.level(lux: 134, baseline: 0.8) - 0.8 * AutoBrightnessCurve.level(lux: 134)) < 0.001)
        #expect(abs(AutoBrightnessCurve.level(lux: 1, baseline: 0.8) - 0.08) < 0.001)
        // In sunlight the standard asks for 130%, so 80% of it is still full.
        #expect(AutoBrightnessCurve.level(lux: 8_000, baseline: 0.8) == 1)
    }

    @Test func theSliderSetsTheLevel() {
        let lowered = AutoBrightnessCurve.baseline(learnedFrom: 0.4, lux: 110, current: 1)
        #expect(abs(AutoBrightnessCurve.level(lux: 110, baseline: lowered) - 0.4) < 0.001)
        #expect(lowered < 1)
        // The slider at the top in sunlight does not lower the curve elsewhere.
        #expect(AutoBrightnessCurve.baseline(learnedFrom: 1, lux: 8_000, current: 1) == 1)
        // Nor past the ends.
        #expect(AutoBrightnessCurve.baseline(learnedFrom: 0.001, lux: 110, current: 1) == AutoBrightnessCurve.baselines.lowerBound)
    }

    @Test func autoBrightnessDrivesInUseAndTheFaceAndScalesNobodyNearby() {
        let levels = BrightnessLevels.standard
        let curve = AutoBrightnessCurve.level(lux: 100)
        let active = levels.target(for: KioskState(condition: .active, isInteracting: true, isNight: false), roomLux: 100)
        let ambient = levels.target(for: KioskState(condition: .ambient, isInteracting: false, isNight: false), roomLux: 100)
        let dimmed = levels.target(for: KioskState(condition: .dimmed, isInteracting: false, isNight: false), roomLux: 100)
        let night = levels.target(for: KioskState(condition: .night, isInteracting: false, isNight: true), roomLux: 100)
        #expect(active == curve && ambient == curve)
        #expect(abs(dimmed - curve * levels.dimmed / levels.active) < 0.001)
        #expect(night == levels.night)
    }

    @Test func fixedLevelsWithoutARoomReading() {
        let levels = BrightnessLevels.standard
        let value = levels.target(for: KioskState(condition: .active, isInteracting: true, isNight: false), roomLux: nil)
        #expect(value == levels.active)
    }
}

@Suite struct FollowSystemBrightnessTests {
    private let levels = BrightnessLevels.standard

    @Test func dimsRelativeToTheSystemLevelAndNeverBrightens() {
        let dimmed = KioskBrightness.dimmedLevel(for: KioskState(condition: .dimmed, isInteracting: false, isNight: false),
                                                 base: 0.6, levels: levels)
        #expect(abs(dimmed - 0.6 * levels.dimmed / levels.active) < 0.011)
        let nightInDarkRoom = KioskBrightness.dimmedLevel(for: KioskState(condition: .night, isInteracting: true, isNight: true),
                                                          base: 0.08, levels: levels)
        #expect(nightInDarkRoom <= 0.08)
        #expect(KioskBrightness.dimmedLevel(for: KioskState(condition: .sleeping, isInteracting: false, isNight: false),
                                            base: 0.5, levels: levels) == 0)
    }
}

@Suite struct DaylightTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    private func date(day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func weather(sunrise: Date?, sunset: Date?) -> WeatherSnapshot {
        WeatherSnapshot(locationName: "Test", temperature: 50, conditionText: "Clear", symbolName: "sun.max",
                        sunrise: sunrise, sunset: sunset)
    }

    @Test func dayFromSunriseToSunset() {
        let forecast = weather(sunrise: date(day: 14, hour: 6, minute: 50), sunset: date(day: 14, hour: 16, minute: 30))
        #expect(!Daylight.isDay(at: date(day: 14, hour: 6, minute: 40), weather: forecast, calendar: calendar))
        #expect(Daylight.isDay(at: date(day: 14, hour: 12), weather: forecast, calendar: calendar))
        #expect(!Daylight.isDay(at: date(day: 14, hour: 16, minute: 31), weather: forecast, calendar: calendar))
        // Yesterday's forecast still works after midnight.
        #expect(Daylight.isDay(at: date(day: 15, hour: 9), weather: forecast, calendar: calendar))
        #expect(!Daylight.isDay(at: date(day: 15, hour: 2), weather: forecast, calendar: calendar))
    }

    @Test func fixedHoursWithoutSunTimes() {
        #expect(Daylight.isDay(at: date(day: 14, hour: 9), weather: nil, calendar: calendar))
        #expect(!Daylight.isDay(at: date(day: 14, hour: 20), weather: weather(sunrise: nil, sunset: nil), calendar: calendar))
    }

    @Test func automaticAppearanceFollowsTheSun() {
        #expect(AppearanceChoice.automatic.colorScheme(isDaylight: true) == .light)
        #expect(AppearanceChoice.automatic.colorScheme(isDaylight: false) == .dark)
        #expect(AppearanceChoice.dark.colorScheme(isDaylight: true) == .dark)
    }
}
