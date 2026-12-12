import Foundation
import Testing
@testable import PistaSolKit

struct PlacePointTests {
    let file = Bundle.module.url(forResource: "places", withExtension: "pmtiles", subdirectory: "Fixtures")!

    @Test func readsEveryAreaInTheTilesOnce() throws {
        let places = try PlacePoint.all(inTiles: file)
        #expect(places.map(\.name) == ["Gràcia", "Sant Antoni", "Centre", "Centre"])   // bigger areas first, no city
        #expect(places.map(\.rank) == [0, 1, 2, 2])
        #expect(abs(places[0].at.lon - 2.1567) < 0.0002)
        #expect(abs(places[0].at.lat - 41.4036) < 0.0002)
    }

    @Test func sameNamesFarApartAreDifferentPlaces() throws {
        let centres = try PlacePoint.all(inTiles: file).filter { $0.name == "Centre" }
        #expect(abs(centres[0].at.lon - centres[1].at.lon) > 0.5)
    }

    /// Les Corts is a district and a neighbourhood in it: one name on the map, the district's.
    @Test func aNameIsNotRepeatedNextToItself() {
        let district = PlacePoint(name: "Les Corts", rank: 0, at: GeoPoint(lon: 2.1300, lat: 41.3850))
        let inside = PlacePoint(name: "Les Corts", rank: 2, at: GeoPoint(lon: 2.1370, lat: 41.3860))
        let elsewhere = PlacePoint(name: "Les Corts", rank: 2, at: GeoPoint(lon: 2.2300, lat: 41.3850))
        #expect(PlacePoint.withoutRepeats([district, inside, elsewhere]) == [district, elsewhere])
    }

    @Test func aFileThatIsNotTilesThrows() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "not-tiles-\(UUID().uuidString)")
        try Data("hello".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: (any Error).self) { try PlacePoint.all(inTiles: url) }
    }
}

struct LabelPlanTests {
    /// Degrees of longitude that take `points` on the screen at `zoom`.
    private func degrees(_ points: Double, zoom: Double) -> Double { points / (512 * pow(2, zoom)) * 360 }
    private func label(_ lon: Double, _ lat: Double = 0, width: Double = 100) -> LabelPlan.Label {
        .init(at: GeoPoint(lon: lon, lat: lat), width: width, height: 12)
    }

    @Test func aLabelShowsFromTheZoomWhereItClearsTheOneBefore() {
        // the two need 100 + 20 points between their centres, which they have from zoom 14
        let zooms = LabelPlan.minZooms([label(0), label(degrees(120, zoom: 14))], air: 20)
        #expect(zooms[0] == -.infinity)
        #expect(abs(zooms[1] - 14) < 0.001)
    }

    @Test func oneAboveTheOtherNeedsOnlyItsHeight() {
        let zooms = LabelPlan.minZooms([label(0), label(0, degrees(32, zoom: 13))], air: 20)
        #expect(abs(zooms[1] - 13) < 0.001)
    }

    @Test func aLabelNotYetShownTakesNoRoom() {
        // b waits for a until zoom 15; c is near b, but clear of it from 14, when b is not there yet
        let b = degrees(120, zoom: 15)
        let zooms = LabelPlan.minZooms([label(0), label(b), label(b + degrees(120, zoom: 14))], air: 20)
        #expect(abs(zooms[1] - 15) < 0.001)
        #expect(zooms[2] < 14)
    }

    @Test func atTheSamePointTheSecondNeverShows() {
        #expect(LabelPlan.minZooms([label(0), label(0)], air: 20)[1] == .infinity)
    }

    @Test func noTwoLabelsEverOverlapAtAnyZoomOrTurn() {
        var seed: UInt64 = 7
        func random() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 40) / Double(1 << 24) }
        let labels = (0..<150).map { _ in label(2 + random() * 0.2, 41 + random() * 0.15, width: 40 + random() * 120) }
        for turn in [0.0, 35] {
            let zooms = LabelPlan.minZooms(labels, air: 0, turned: turn)
            for z in stride(from: 11.0, through: 17, by: 0.5) {
                let on = labels.indices.filter { zooms[$0] <= z }
                let at = on.map { LabelPlan.onScreen(labels[$0].at, zoom: z, turned: turn) }
                for i in on.indices { for j in on.indices where j > i {
                    let a = labels[on[i]], b = labels[on[j]]
                    let clear = abs(at[i].x - at[j].x) >= (a.width + b.width) / 2 - 0.01 || abs(at[i].y - at[j].y) >= 12 - 0.01
                    #expect(clear)
                } }
            }
        }
    }
}
