import Foundation
import Testing
@testable import PistaSolKit

private let home = GeoPoint(lon: 2.1700, lat: 41.3870)
private let club = GeoPoint(lon: 2.1458, lat: 41.3672)   // about 3 km away
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

@Test func firstPressWaitsForAFix() {
    var r = Recentre()
    #expect(r.pressed(lastFix: nil, at: t0) == nil)
    #expect(r.fixArrived(home) == home)
    #expect(r.fixArrived(club) == nil)   // only the fix the press asked for moves the map
}

@Test func recentFixMovesAtOnceAndAFreshFixNearbyDoesNotMoveAgain() {
    var r = Recentre()
    #expect(r.pressed(lastFix: Fix(point: home, time: t0), at: t0.addingTimeInterval(20)) == home)
    #expect(r.fixArrived(GeoPoint(lon: 2.17005, lat: 41.38702)) == nil)
}

@Test func freshFixFarFromTheShownOneMovesTheMapAgain() {
    var r = Recentre()
    #expect(r.pressed(lastFix: Fix(point: home, time: t0), at: t0.addingTimeInterval(20)) == home)
    #expect(r.fixArrived(club) == club)
}

@Test func oldFixIsNotShownWhileWaiting() {
    var r = Recentre()
    #expect(r.pressed(lastFix: Fix(point: home, time: t0), at: t0.addingTimeInterval(3600)) == nil)
    #expect(r.fixArrived(club) == club)
}

@Test func failureAfterAnOldFixFallsBackToItAndAfterNothingAsksForANotice() {
    var r = Recentre()
    _ = r.pressed(lastFix: Fix(point: home, time: t0), at: t0.addingTimeInterval(3600))
    #expect(r.failed() == .show(home))
    var none = Recentre()
    _ = none.pressed(lastFix: nil, at: t0)
    #expect(none.failed() == .notice)
    var shown = Recentre()
    _ = shown.pressed(lastFix: Fix(point: home, time: t0), at: t0)
    #expect(shown.failed() == .nothing)
}

@Test func whileTrackingTheLastFixShowsAtOnceHoweverOldAndLaterFixesLeaveTheMapAlone() {
    // continuous updates only report movement, so a still phone's last fix is old yet still where it is
    var r = Recentre()
    #expect(r.pressed(lastFix: Fix(point: home, time: t0), at: t0.addingTimeInterval(3600), tracking: true) == home)
    #expect(r.fixArrived(club) == nil)   // walking on later does not pull the map along
}
