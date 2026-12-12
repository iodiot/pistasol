import Foundation
import Testing
@testable import PistaSolKit

private let spain = TimeZone(identifier: "Europe/Madrid")!
private func at(_ hour: Double) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = spain
    return c.date(from: DateComponents(year: 2026, month: 12, day: 12))!.addingTimeInterval(hour * 3600)
}
/// Up at 8, in shade till 10, partly till 11, in the sun till 14, partly till 15, in shade till sunset at 17.5.
private let profile: [(Date, Exposure)] = stride(from: 0.0, to: 24, by: 0.25).map { h in
    (at(h), h < 8 || h >= 17.5 ? .noSun : h < 10 ? .shade : h < 11 ? .partly : h < 14 ? .sun : h < 15 ? .partly : .shade)
}
private let times = SunTimes(sunrise: at(8.1), sunset: at(17.4), goldenHourStart: nil)
private func note(_ hour: Double, _ p: [(Date, Exposure)] = profile, eyes: CourtEnd? = nil, until: Date? = nil, lit: Bool? = nil,
                  exposure: Exposure? = nil) -> SunNote {
    sunNote(at: at(hour), exposure: exposure ?? p.last { $0.0 <= at(hour) }!.1, eyes: eyes, eyesUntil: until, profile: p, times: times, lit: lit)
}

struct SunNoteTests {
    @Test func byDayItSaysWhatChangesNext() {
        #expect(note(9) == .sunFrom(at(10)))
        #expect(note(10.5) == .allSunFrom(at(11)))
        #expect(note(12) == .shadeFrom(at(14)))
        #expect(note(14.5) == .allShadeFrom(at(15)))
        #expect(note(16) == .noMoreSun)
    }

    @Test func sunThatStaysStaysUntilSunset() {
        let open = profile.map { ($0.0, $0.1 == .noSun ? Exposure.noSun : .sun) }
        #expect(note(12, open) == .sunUntilSunset(at(17.4)))
    }

    @Test func sunInTheEyesComesFirst() {
        #expect(note(12, eyes: .a, until: at(12.75)) == .eyes(.a, until: at(12.75)))
    }

    @Test func beforeSunriseItSaysWhenTheSunComes() {
        #expect(note(6.5) == .sunrise(at(8.1), here: at(10)))
        let dark = profile.map { ($0.0, $0.1 == .noSun ? Exposure.noSun : .shade) }
        #expect(note(6.5, dark) == .sunrise(at(8.1), here: nil))
    }

    @Test func atNightItSaysWhetherTheCourtIsLit() {
        #expect(note(20, lit: true) == .lights(true))
        #expect(note(20, lit: false) == .lights(false))
        #expect(note(20) == .sunset(at(17.4)))
    }

    @Test func underARoofNothingOfItMatters() {
        #expect(note(12, exposure: .underRoof) == .sheltered)
        #expect(note(22, exposure: .underRoof) == .sheltered)
    }

    @Test func whileTheDayIsNotWorkedOutThereIsStillSomething() {
        #expect(note(12, [], exposure: .sun) == .sunset(at(17.4)))
        #expect(note(6, [], exposure: .noSun) == .sunrise(at(8.1), here: nil))
    }
}
