import Foundation
import Testing
@testable import PistaSolKit

let fixturePack = Bundle.module.url(forResource: "test-pack", withExtension: nil, subdirectory: "Fixtures")!

@Test func readsManifest() throws {
    let pack = try CityPack(directory: fixturePack)
    #expect(pack.manifest.timezone == "Europe/Madrid")
    #expect(pack.manifest.city == "test")
}

@Test func readsCourtsIncludingNodeCourt() throws {
    let courts = try CityPack(directory: fixturePack).courts()
    #expect(courts.count == 4)   // 3 mapped + 1 unmapped club court
    let node = try #require(courts.first { $0.id == "node/103" })
    #expect(node.polygon == nil && node.bearingDeg == nil && !node.hasReliableOrientation)
    let roofed = try #require(courts.first { $0.id == "way/101" })
    #expect(roofed.covered == true && roofed.isUnderRoof && roofed.clubID == "way/200")
    #expect(abs(roofed.bearingDeg! - 90) < 1)
    #expect((roofed.polygon?.count ?? 0) >= 4)
    #expect(roofed.lit == true)
}

@Test func readsClubs() throws {
    let club = try #require(try CityPack(directory: fixturePack).clubs().first { $0.id == "way/200" })
    #expect(club.name == "Club Test" && club.website == "https://club.test")
}

@Test func buildingsInBoundsUseRTree() throws {
    let b = try CityPack(directory: fixturePack).buildings(
        in: GeoBounds(minLon: 2.1500, minLat: 41.4000, maxLon: 2.1502, maxLat: 41.4001))
    #expect(b.map(\.id) == ["way/300"])
    #expect(b[0].isRoof && b[0].rings[0].count >= 4)
}

@Test func boundsExpandByMetres() {
    let b = GeoBounds(minLon: 2.0, minLat: 41.0, maxLon: 2.0, maxLat: 41.0).expanded(byMetres: 111.32)
    #expect(abs(b.maxLat - 41.001) < 1e-5)
    #expect(b.maxLon > 2.001)
}

@Test func missingDirectoryThrows() {
    #expect(throws: (any Error).self) { try CityPack(directory: URL(filePath: "/nope")) }
}
