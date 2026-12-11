import Foundation
import Testing
@testable import PistaSolKit

// MARK: wind relative to the court

@Test func windAlongTheCourtFromA() {
    // bearing 0: A is the south end; wind from the south blows from A towards B
    #expect(courtWind(court: openCourt(), weather: hour("2026-06-15T18:00:00", wind: 20, from: 180)) == .along(from: .a, kmh: 20))
    #expect(courtWind(court: openCourt(), weather: hour("2026-06-15T18:00:00", wind: 20, from: 0)) == .along(from: .b, kmh: 20))
}

@Test func windAcrossDiagonalCalm() {
    #expect(courtWind(court: openCourt(), weather: hour("2026-06-15T18:00:00", wind: 20, from: 90)) == .across(kmh: 20))
    #expect(courtWind(court: openCourt(), weather: hour("2026-06-15T18:00:00", wind: 20, from: 135)) == .diagonal(from: .a, kmh: 20))
    #expect(courtWind(court: openCourt(), weather: hour("2026-06-15T18:00:00", wind: 5, from: 90)) == .calm)
}

@Test func noCourtWindUnderARoofOrWithoutOrientation() {
    #expect(courtWind(court: openCourt(covered: true), weather: hour("2026-06-15T18:00:00", wind: 20)) == nil)
    #expect(courtWind(court: court(bearing: nil), weather: hour("2026-06-15T18:00:00", wind: 20)) == nil)
}

// MARK: warnings

@Test func warningsFromThresholds() {
    let at = utc("2026-06-15T18:10:00")
    let day = ForecastDay(hours: [hour("2026-06-15T16:00:00", mm: 1.2), hour("2026-06-15T17:00:00"),
                                 hour("2026-06-15T18:00:00", temp: 33, gust: 35, rain: 0.5, uv: 9)])
    let w = playWarnings(court: openCourt(), weather: day, at: at)
    #expect(w.contains(.windy(gustKmh: 35)))
    #expect(w.contains(.rainLikely(percent: 50)))
    #expect(w.contains(.wetCourt(hoursAgo: 2)))
    #expect(w.contains(.highUV(9)))
    #expect(w.contains(.heat(33)))
}

@Test func calmDryDayHasNoWarnings() {
    let day = ForecastDay(hours: [hour("2026-06-15T18:00:00")])
    #expect(playWarnings(court: openCourt(), weather: day, at: utc("2026-06-15T18:10:00")).isEmpty)
}

@Test func coveredCourtIgnoresWindRainAndUV() {
    let day = ForecastDay(hours: [hour("2026-06-15T18:00:00", gust: 50, rain: 0.9, uv: 10)])
    #expect(playWarnings(court: openCourt(covered: true), weather: day, at: utc("2026-06-15T18:10:00")).isEmpty)
}

// MARK: best time

/// A 15-minute profile for 15 June (local) with shade between the given local times, sun elsewhere by day.
func profile(shadeFrom: String, to: String) -> [(Date, Exposure)] {
    let (start, end) = localDayRange(containing: utc("2026-06-15T12:00:00"), timeZone: madrid)
    let a = AppLike.local("2026-06-15T" + shadeFrom), b = AppLike.local("2026-06-15T" + to)
    var out: [(Date, Exposure)] = []
    var t = start
    while t < end {
        let up = sunPosition(at: t, lat: bcn.lat, lon: bcn.lon).isUp
        out.append((t, t >= a && t < b ? .shade : up ? .sun : .noSun))
        t.addTimeInterval(900)
    }
    return out
}

enum AppLike {
    static func local(_ s: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = madrid; f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f.date(from: s)!
    }
}

func calmDay() -> ForecastDay {
    let start = localDayRange(containing: utc("2026-06-15T12:00:00"), timeZone: madrid).start
    return ForecastDay(hours: (0..<24).map { h in
        HourlyWeather(date: start.addingTimeInterval(Double(h) * 3600), temperatureC: 22, feelsLikeC: 22, windKmh: 6,
                      gustKmh: 10, windFromDeg: 180, rainChance: 0, rainMm: 0, uvIndex: 3, symbol: "sun.max")
    })
}

@Test func bestTimeIsTheShadyWindow() throws {
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "21:30"), weather: calmDay(),
                                     openingHours: nil, from: AppLike.local("2026-06-15T12:00"), timeZone: madrid))
    #expect(clockLabel(best.start, timeZone: madrid) == "20:00" && clockLabel(best.end, timeZone: madrid) == "21:30")
    #expect(best.exposure == .shade && best.windWord == "light")
}

@Test func rainCutsTheWindow() throws {
    var day = calmDay()
    day.hours = day.hours.map { h in
        var h = h
        if clockLabel(h.date, timeZone: madrid) == "20:00" { h.rainChance = 0.6 }
        return h
    }
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "21:45"), weather: day,
                                     openingHours: nil, from: AppLike.local("2026-06-15T12:00"), timeZone: madrid))
    #expect(clockLabel(best.start, timeZone: madrid) == "21:00" && clockLabel(best.end, timeZone: madrid) == "21:45")
}

@Test func tooShortShadeStillGivesABestTime() throws {
    // 15 minutes of shade is too short to play in; the best time is then the best of the rest, and it says
    // when that means the sun
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "20:15"),
                                     weather: calmDay(), openingHours: nil, from: AppLike.local("2026-06-15T12:00"),
                                     timeZone: madrid))
    #expect(best.end.timeIntervalSince(best.start) >= 1800 && best.end.timeIntervalSince(best.start) <= 5400)
    #expect(best.rainChance == nil && !best.gusty)
}

func weather(_ base: ForecastDay = calmDay(), _ change: (inout HourlyWeather) -> Void) -> ForecastDay {
    var day = base
    day.hours = day.hours.map { h in var h = h; change(&h); return h }
    return day
}

@Test func noShadeAllDayGivesAWindowInTheSun() throws {
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "23:00", to: "23:30"),
                                     weather: calmDay(), openingHours: nil, from: AppLike.local("2026-06-15T12:00"),
                                     timeZone: madrid))
    #expect(best.exposure == .sun)
    #expect(best.end.timeIntervalSince(best.start) <= 5400)
}

@Test func theShadeWinsOverTheSunEvenWhenShort() throws {
    // half an hour of shade beats hours of sun
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "20:30"),
                                     weather: calmDay(), openingHours: nil, from: AppLike.local("2026-06-15T12:00"),
                                     timeZone: madrid))
    #expect(clockLabel(best.start, timeZone: madrid) == "20:00" && best.exposure == .shade)
}

@Test func gustsAllDayStillGiveTheShadyWindowMarkedGusty() throws {
    let gusty = weather { $0.gustKmh = 38; $0.windKmh = 26 }
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "21:30"),
                                     weather: gusty, openingHours: nil, from: AppLike.local("2026-06-15T12:00"),
                                     timeZone: madrid))
    #expect(clockLabel(best.start, timeZone: madrid) == "20:00" && best.exposure == .shade)
    #expect(best.gusty && best.rainChance == nil)
}

@Test func rainAllDayGivesTheDriestHourWithItsChance() throws {
    let wet = weather { h in
        h.rainChance = clockLabel(h.date, timeZone: madrid) == "17:00" ? 0.45 : 0.85
        h.rainMm = 1
    }
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "21:30"),
                                     weather: wet, openingHours: nil, from: AppLike.local("2026-06-15T12:00"),
                                     timeZone: madrid))
    #expect(clockLabel(best.start, timeZone: madrid) == "17:00" && clockLabel(best.end, timeZone: madrid) == "18:00")
    #expect(best.rainChance == 0.45)
}

@Test func rainDoesNotMatterUnderARoof() throws {
    let wet = weather { $0.rainChance = 0.9; $0.rainMm = 3 }
    let best = try #require(bestTime(court: openCourt(covered: true), profile: profile(shadeFrom: "20:00", to: "21:30"),
                                     weather: wet, openingHours: nil, from: AppLike.local("2026-06-15T12:00"),
                                     timeZone: madrid))
    #expect(best.rainChance == nil)
}

@Test func nothingLeftOfTheDayGivesNothing() {
    // after 22:00 there is no time left to play today: the app then looks at tomorrow
    #expect(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "21:30"), weather: calmDay(),
                     openingHours: nil, from: AppLike.local("2026-06-15T22:10"), timeZone: madrid) == nil)
}

@Test func anUnknownOrientationStillGetsABestTime() throws {
    let unknown = profile(shadeFrom: "23:00", to: "23:30").map { ($0.0, $0.1 == .noSun ? Exposure.noSun : .unknown) }
    let best = try #require(bestTime(court: court(bearing: nil), profile: unknown, weather: calmDay(), openingHours: nil,
                                     from: AppLike.local("2026-06-15T12:00"), timeZone: madrid))
    #expect(best.exposure == .unknown)
}

@Test func withoutWeatherUsesSunOnly() throws {
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "21:30"), weather: nil,
                                     openingHours: nil, from: AppLike.local("2026-06-15T12:00"), timeZone: madrid))
    #expect(clockLabel(best.start, timeZone: madrid) == "20:00" && best.temperatureC == nil)
}

@Test func openingHoursClipTheWindow() throws {
    let best = try #require(bestTime(court: openCourt(), profile: profile(shadeFrom: "20:00", to: "21:30"), weather: calmDay(),
                                     openingHours: "Mo-Su 09:00-21:00", from: AppLike.local("2026-06-15T12:00"), timeZone: madrid))
    #expect(clockLabel(best.end, timeZone: madrid) == "21:00")
}

@Test func openingHoursParsing() {
    let monday = AppLike.local("2026-06-15T12:00")      // a Monday
    let saturday = AppLike.local("2026-06-20T12:00")
    #expect(labels(openIntervals("Mo-Fr 08:00-23:00; Sa-Su 09:00-21:00", on: monday, timeZone: madrid)) == ["08:00-23:00"])
    #expect(labels(openIntervals("Mo-Fr 08:00-23:00; Sa-Su 09:00-21:00", on: saturday, timeZone: madrid)) == ["09:00-21:00"])
    #expect(openIntervals("by appointment", on: monday, timeZone: madrid) == nil)
}

@Test func bestTimeWordFollowsTheMajority() throws {
    // shade 20:00–20:30 then partly until 21:30: mostly partly → .partly
    var p = profile(shadeFrom: "20:00", to: "20:30")
    let partlyFrom = AppLike.local("2026-06-15T20:30"), partlyTo = AppLike.local("2026-06-15T21:30")
    p = p.map { ($0.0, $0.0 >= partlyFrom && $0.0 < partlyTo ? .partly : $0.1) }
    let best = try #require(bestTime(court: openCourt(), profile: p, weather: nil, openingHours: nil,
                                     from: AppLike.local("2026-06-15T12:00"), timeZone: madrid))
    #expect(best.exposure == .partly)
}

// MARK: opening hours, real-world forms

func labels(_ iv: [(start: Date, end: Date)]?) -> [String]? {
    iv?.map { "\(clockLabel($0.start, timeZone: madrid))-\(clockLabel($0.end, timeZone: madrid))" }
}

@Test func openingHoursWithAMiddayBreak() {
    let sat = AppLike.local("2026-06-20T12:00")
    #expect(labels(openIntervals("Mo-Fr 08:00-23:00; Sa-Su 09:00-14:30, 16:30-21:30", on: sat, timeZone: madrid))
            == ["09:00-14:30", "16:30-21:30"])
}

@Test func laterRuleOverridesEarlierForTheSameDay() {
    let sat = AppLike.local("2026-06-20T12:00")
    #expect(labels(openIntervals("Mo-Su 08:00-23:00; Sa 09:00-14:00", on: sat, timeZone: madrid)) == ["09:00-14:00"])
}

@Test func closingAfterMidnightRunsIntoTheNextDay() throws {
    let mon = AppLike.local("2026-06-15T12:00")
    let late = try #require(openIntervals("Mo-Su 07:00-01:00", on: mon, timeZone: madrid))
    #expect(labels(late) == ["07:00-01:00"])
    #expect(late[0].end == AppLike.local("2026-06-16T01:00"))
}

@Test func hoursFollowTheClockOnTheDayItChanges() {
    // 28 March 2027: the clocks go forward at 02:00
    let day = AppLike.local("2027-03-28T12:00")
    #expect(labels(openIntervals("Mo-Su 08:00-22:00", on: day, timeZone: madrid)) == ["08:00-22:00"])
}

@Test func offMeansClosedAndUnknownSyntaxMeansUnknown() {
    let sun = AppLike.local("2026-06-21T12:00"), mon = AppLike.local("2026-06-15T12:00")
    #expect(labels(openIntervals("Mo-Fr 08:00-22:00; Sa,Su off", on: sun, timeZone: madrid)) == [])
    #expect(openIntervals("Jun-Sep Su 09:00-14:00", on: mon, timeZone: madrid) == nil)
    #expect(labels(openIntervals("Mo-Fr 08:00-22:00", on: sun, timeZone: madrid)) == [])   // not listed → closed
}

@Test func bestTimeSkipsTheMiddayBreak() throws {
    // shade all afternoon on Saturday 20 June; club closed 14:30–16:30
    let (start, end) = localDayRange(containing: AppLike.local("2026-06-20T12:00"), timeZone: madrid)
    let a = AppLike.local("2026-06-20T13:00"), b = AppLike.local("2026-06-20T17:00")
    var p: [(Date, Exposure)] = []
    var t = start
    while t < end { p.append((t, t >= a && t < b ? .shade : .sun)); t.addTimeInterval(900) }
    let best = try #require(bestTime(court: openCourt(), profile: p, weather: nil,
                                     openingHours: "Sa-Su 09:00-14:30, 16:30-21:30", from: start, timeZone: madrid))
    #expect(clockLabel(best.start, timeZone: madrid) == "13:00" && clockLabel(best.end, timeZone: madrid) == "14:30")
}

@Test(arguments: [(8.0, WindStrength.light), (19.9, .light), (20.0, .moderate), (29.9, .moderate), (30.0, .strong), (55.0, .strong)])
func windStrengthBands(kmh: Double, expected: WindStrength) {
    #expect(windStrength(kmh: kmh) == expected)
}
