import Foundation
import Testing
@testable import PistaSolKit

private let morning = AppLike.local("2026-12-10T09:00")
private let evening = AppLike.local("2026-12-10T18:00")

@Test func theTimeShownRunsWithTheClock() {
    var t = ShownTime(now: morning)
    t.tick(now: morning.addingTimeInterval(60))
    #expect(t.date == morning.addingTimeInterval(60) && t.isNow)
}

@Test func aTimeOfOnesOwnStaysPut() {
    var t = ShownTime(now: morning)
    t.pick(evening)
    t.tick(now: morning.addingTimeInterval(600))
    #expect(t.date == evening && !t.isNow)
    t.showNow(morning.addingTimeInterval(900))
    #expect(t.date == morning.addingTimeInterval(900) && t.isNow)
}

@Test func comingBackAfterAWhileShowsNow() {
    var t = ShownTime(now: morning)
    t.pick(AppLike.local("2026-12-12T11:00"))
    // a look at a message: the time picked is still there
    t.left(at: morning)
    t.cameBack(at: morning.addingTimeInterval(120))
    #expect(t.date == AppLike.local("2026-12-12T11:00"))
    // the evening: a new look at the courts
    t.left(at: morning.addingTimeInterval(300))
    t.cameBack(at: evening)
    #expect(t.date == evening && t.isNow)
}

@Test func comingBackAtOnceStillCatchesUpWithTheClock() {
    var t = ShownTime(now: morning)
    t.left(at: morning)
    t.cameBack(at: morning.addingTimeInterval(240))
    #expect(t.date == morning.addingTimeInterval(240) && t.isNow)
}

@Test func aTimeSetForAPictureIsNotMoved() {
    var t = ShownTime(fixed: evening)
    t.tick(now: morning)
    t.left(at: morning)
    t.cameBack(at: morning.addingTimeInterval(90_000))
    #expect(t.date == evening)
}

@Test func aPickedHourIsTheSameHourInACityOfAnotherTimeZone() {
    let madrid = TimeZone(identifier: "Europe/Madrid")!, lisbon = TimeZone(identifier: "Europe/Lisbon")!
    var t = ShownTime(now: morning)
    t.pick(evening)
    t.move(from: madrid, to: lisbon)
    #expect(t.date == evening.addingTimeInterval(3600))      // six in the evening there, too
    var now = ShownTime(now: morning)
    now.move(from: madrid, to: lisbon)
    #expect(now.date == morning && now.isNow)                // now is now everywhere
}
