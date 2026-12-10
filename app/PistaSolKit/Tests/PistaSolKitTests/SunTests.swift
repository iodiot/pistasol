import Foundation
import Testing
@testable import PistaSolKit

let bcn = (lat: 41.3874, lon: 2.1686)
let madrid = TimeZone(identifier: "Europe/Madrid")!

func utc(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "Z")! }

@Test(arguments: [
    ("2026-06-21T12:00:00", 185.09, 71.99),
    ("2026-12-21T09:00:00", 140.40, 14.23),
    ("2026-03-20T17:00:00", 260.21, 10.98),
    ("2026-09-15T06:00:00", 89.95, 4.49),
])
func sunPositionMatchesReference(time: String, az: Double, alt: Double) {
    let p = sunPosition(at: utc(time), lat: bcn.lat, lon: bcn.lon)
    #expect(abs(p.azimuthDeg - az) < 0.5)
    #expect(abs(p.altitudeDeg - alt) < 0.5)
}

@Test func sunIsDownAtNight() {
    #expect(!sunPosition(at: utc("2026-12-21T23:00:00"), lat: bcn.lat, lon: bcn.lon).isUp)
}

@Test(arguments: [
    ("2026-06-21", "04:18", "19:28"),
    ("2026-12-21", "07:14", "16:24"),
])
func sunriseSunsetMatchReference(day: String, rise: String, set: String) throws {
    let t = sunTimes(on: utc(day + "T12:00:00"), lat: bcn.lat, lon: bcn.lon, timeZone: madrid)
    let sunrise = try #require(t.sunrise), sunset = try #require(t.sunset)
    #expect(abs(sunrise.timeIntervalSince(utc(day + "T" + rise + ":00"))) <= 120)
    #expect(abs(sunset.timeIntervalSince(utc(day + "T" + set + ":00"))) <= 120)
    let golden = try #require(t.goldenHourStart)
    #expect(golden < sunset && golden > sunrise)
}

@Test func sunTimesOnDSTStartDayStayOnThatLocalDay() throws {
    let t = sunTimes(on: utc("2026-03-29T12:00:00"), lat: bcn.lat, lon: bcn.lon, timeZone: madrid)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = madrid
    let rise = try #require(t.sunrise), set = try #require(t.sunset)
    #expect(cal.component(.day, from: rise) == 29 && cal.component(.day, from: set) == 29)
    // reference (astral): 07:39:56 CEST
    #expect(abs(rise.timeIntervalSince(utc("2026-03-29T05:39:56"))) <= 120)
}

@Test(arguments: [("2026-03-29T12:00:00", 23.0), ("2026-10-25T12:00:00", 25.0), ("2026-06-21T12:00:00", 24.0)])
func localDayLengthOnDSTDays(day: String, hours: Double) {
    let (start, end) = localDayRange(containing: utc(day), timeZone: madrid)
    #expect(end.timeIntervalSince(start) == hours * 3600)
}

@Test func sliderMinutesRoundTripOnDSTDays() {
    for day in ["2026-03-29T12:00:00", "2026-10-25T12:00:00"] {
        for minutes in stride(from: 0.0, through: 1380.0, by: 45) {
            let d = dateForSlider(minutes: minutes, day: utc(day), timeZone: madrid)
            #expect(abs(sliderMinutes(for: d, timeZone: madrid) - minutes) < 0.001)
        }
    }
}

@Test func sliderRangeStartsBeforeSunriseAndEndsAt22() throws {
    let winter = sliderRange(day: utc("2026-12-21T12:00:00"), lat: bcn.lat, lon: bcn.lon, timeZone: madrid)
    #expect(winter.lowerBound == 6 * 60)            // sunrise 08:14 local, so 06:00 wins
    #expect(winter.upperBound == 22 * 60)
    let summer = sliderRange(day: utc("2026-06-21T12:00:00"), lat: bcn.lat, lon: bcn.lon, timeZone: madrid)
    #expect(summer.lowerBound < 6 * 60 && summer.lowerBound > 5 * 60)   // sunrise 06:18 local minus 30 min
}

@Test func clockLabelUsesLocalWallTime() {
    #expect(clockLabel(utc("2026-06-21T16:30:00"), timeZone: madrid) == "18:30")
}

@Test(arguments: [("2026-12-10T17:00:00", "2026-03-29T12:00:00"), ("2026-12-10T17:00:00", "2026-10-25T12:00:00"),
                  ("2026-03-29T16:00:00", "2026-03-30T12:00:00")])
func changingTheDayKeepsTheWallClockTime(from: String, toDay: String) {
    let moved = sameWallTime(as: utc(from), onDayOf: utc(toDay), timeZone: madrid)
    #expect(clockLabel(moved, timeZone: madrid) == clockLabel(utc(from), timeZone: madrid))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = madrid
    #expect(cal.isDate(moved, inSameDayAs: utc(toDay)))
}

@Test func theMapDarkensGraduallyThroughDusk() {
    #expect(nightDarkness(altitudeDeg: 20) == 0)
    #expect(nightDarkness(altitudeDeg: 3) == 0)              // low sun: still day
    let sunset = nightDarkness(altitudeDeg: 0), dusk = nightDarkness(altitudeDeg: -3)
    #expect(sunset > 0 && sunset < 0.5)                      // at sunset it has only begun
    #expect(dusk > sunset && dusk < 1)
    #expect(nightDarkness(altitudeDeg: -6) == 1)             // the end of civil twilight: night
    #expect(nightDarkness(altitudeDeg: -30) == 1)
}

@Test func courtsTurnFromShadeToNightThroughDusk() {
    #expect(duskProgress(altitudeDeg: 5) == 0)
    #expect(duskProgress(altitudeDeg: 0) == 0)            // at sunset a court looks as in shade, no jump
    let mid = duskProgress(altitudeDeg: -3)
    #expect(mid > 0.3 && mid < 0.7)
    #expect(duskProgress(altitudeDeg: -6) == 1)           // the end of civil twilight: night colours
}
