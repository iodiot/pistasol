import Foundation
import SQLite3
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

@Test func readsCourtNumbers() throws {
    let courts = Dictionary(uniqueKeysWithValues: try CityPack(directory: fixturePack).courts().map { ($0.id, $0) })
    #expect(courts["way/101"]?.number == "2")                 // mapped as "Pista 2"
    #expect(courts["way/101"]?.numberEstimated == false)
    #expect(courts["way/102"]?.number == "1")                 // counted to agree with it
    #expect(courts["way/102"]?.numberEstimated == true)
    #expect(courts["node/103"]?.number == nil)
}

@Test func readsAPackFromBeforeCourtNumbers() throws {
    // a city downloaded before numbers were added has no number columns: its courts simply have none
    let dir = FileManager.default.temporaryDirectory.appending(path: "old-pack-\(UUID().uuidString)")
    try FileManager.default.copyItem(at: fixturePack, to: dir)
    defer { try? FileManager.default.removeItem(at: dir) }
    var db: OpaquePointer?
    #expect(sqlite3_open(dir.appending(path: "pack.sqlite").path, &db) == SQLITE_OK)
    #expect(sqlite3_exec(db, "ALTER TABLE courts DROP COLUMN number; ALTER TABLE courts DROP COLUMN number_estimated",
                         nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)
    let courts = try CityPack(directory: dir).courts()
    #expect(courts.count == 4)
    #expect(courts.allSatisfy { $0.number == nil })
}

@Test func readsAClubsOwnCourtCount() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "count-pack-\(UUID().uuidString)")
    try FileManager.default.copyItem(at: fixturePack, to: dir)
    defer { try? FileManager.default.removeItem(at: dir) }
    var db: OpaquePointer?
    #expect(sqlite3_open(dir.appending(path: "pack.sqlite").path, &db) == SQLITE_OK)
    #expect(sqlite3_exec(db, "UPDATE clubs SET courts_total = 16, courts_under_roof = 16 WHERE id = 'way/200'", nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)
    let club = try #require(try CityPack(directory: dir).clubs().first { $0.id == "way/200" })
    #expect(club.courtsTotal == 16 && club.courtsUnderRoof == 16)
    #expect(try CityPack(directory: fixturePack).clubs().allSatisfy { $0.courtsTotal == nil })
}

@Test func readsAPackFromBeforeClubCourtCounts() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "old-club-pack-\(UUID().uuidString)")
    try FileManager.default.copyItem(at: fixturePack, to: dir)
    defer { try? FileManager.default.removeItem(at: dir) }
    var db: OpaquePointer?
    #expect(sqlite3_open(dir.appending(path: "pack.sqlite").path, &db) == SQLITE_OK)
    #expect(sqlite3_exec(db, "ALTER TABLE clubs DROP COLUMN courts_total; ALTER TABLE clubs DROP COLUMN courts_under_roof",
                         nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)
    #expect(try CityPack(directory: dir).clubs().count == CityPack(directory: fixturePack).clubs().count)
}
