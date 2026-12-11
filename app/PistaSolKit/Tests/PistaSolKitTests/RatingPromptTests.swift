import Foundation
import Testing
@testable import PistaSolKit

private func day(_ n: Double) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + n * 86_400) }

/// Someone who used the app on each of `days`.
private func person(usedOn days: [Double]) -> RatingPrompt {
    var p = RatingPrompt()
    for d in days { p.used(on: day(d), calendar: utcCalendar) }
    return p
}
private let utcCalendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }()

@Test func aRatingIsAskedForOnlyOfSomeoneWhoKeepsComingBack() {
    #expect(!person(usedOn: [0]).isDue(at: day(30)))                  // once, a month ago
    #expect(!person(usedOn: [0, 1, 2]).isDue(at: day(2)))             // a lot, but for three days
    #expect(!person(usedOn: [0, 0.1, 0.2, 0.3]).isDue(at: day(9)))    // four times on one day
    #expect(person(usedOn: [0, 2, 5, 8]).isDue(at: day(8)))
}

@Test func aRatingIsNotAskedForAgainForMonths() {
    var p = person(usedOn: [0, 2, 5, 8])
    p.asked(at: day(8))
    for d in [9.0, 40, 100, 127] { p.used(on: day(d), calendar: utcCalendar); #expect(!p.isDue(at: day(d))) }
    p.used(on: day(129), calendar: utcCalendar)
    #expect(p.isDue(at: day(129)))
}

@Test func someoneWhoAnsweredInTheStoreIsLeftAloneForAYear() {
    var p = person(usedOn: [0, 2, 5, 8])
    p.openedStore(at: day(8))
    #expect(!p.isDue(at: day(200)) && p.isDue(at: day(374)))
}

@Test func whatIsRememberedSurvivesARelaunch() throws {
    var p = person(usedOn: [0, 2, 5, 8])
    p.asked(at: day(8))
    let back = try JSONDecoder().decode(RatingPrompt.self, from: JSONEncoder().encode(p))
    #expect(back == p && !back.isDue(at: day(20)))
}
