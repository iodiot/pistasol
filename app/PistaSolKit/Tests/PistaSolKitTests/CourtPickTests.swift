import Testing
@testable import PistaSolKit

struct CourtPickTests {
    private func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [LocalPoint] {
        [LocalPoint(x: x, y: y), LocalPoint(x: x + w, y: y), LocalPoint(x: x + w, y: y + h), LocalPoint(x: x, y: y + h)]
    }

    @Test func theCourtUnderTheFingerWins() {
        // two courts side by side, 2 points apart
        let courts = [box(0, 0, 20, 40), box(22, 0, 20, 40)]
        #expect(CourtPick.hit(at: LocalPoint(x: 19, y: 20), in: courts, reach: 20) == 0)
        #expect(CourtPick.hit(at: LocalPoint(x: 23, y: 20), in: courts, reach: 20) == 1)
    }

    @Test func besideTheCourtsTheNearestEdgeCountsNotTheCentre() {
        // just off the long court's end, though the small one's centre is closer
        let courts = [box(0, 0, 20, 100), box(0, 112, 10, 10)]
        #expect(CourtPick.hit(at: LocalPoint(x: 10, y: 103), in: courts, reach: 20) == 0)
    }

    @Test func farFromAnyCourtNothingIsPicked() {
        #expect(CourtPick.hit(at: LocalPoint(x: 45, y: 20), in: [box(0, 0, 20, 40)], reach: 20) == nil)
        #expect(CourtPick.hit(at: LocalPoint(x: 39, y: 20), in: [box(0, 0, 20, 40)], reach: 20) == 0)
    }

    @Test func aTurnedCourtIsItsShapeNotItsBox() {
        let diamond = [LocalPoint(x: 50.0, y: 0), LocalPoint(x: 100, y: 50), LocalPoint(x: 50, y: 100), LocalPoint(x: 0, y: 50)]
        #expect(CourtPick.hit(at: LocalPoint(x: 50, y: 50), in: [diamond], reach: 5) == 0)
        #expect(CourtPick.hit(at: LocalPoint(x: 8, y: 8), in: [diamond], reach: 5) == nil)
    }
}
