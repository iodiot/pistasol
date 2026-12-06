import Foundation
import Testing
@testable import PistaSolKit

@Test func cacheReusesSceneForBoundsInside() throws {
    let cache = ShadowSceneCache(pack: try CityPack(directory: fixturePack))
    let outer = GeoBounds(minLon: 2.149, minLat: 41.399, maxLon: 2.151, maxLat: 41.401)
    let first = try cache.scene(for: outer)
    let inner = GeoBounds(minLon: 2.1495, minLat: 41.3995, maxLon: 2.1505, maxLat: 41.4005)
    #expect(try cache.scene(for: inner) === first)
    let elsewhere = GeoBounds(minLon: 2.17, minLat: 41.42, maxLon: 2.171, maxLat: 41.421)
    #expect(try cache.scene(for: elsewhere) !== first)
}

@Test func cachedSceneHasTheRoofBuilding() throws {
    let cache = ShadowSceneCache(pack: try CityPack(directory: fixturePack))
    let scene = try cache.scene(for: GeoBounds(minLon: 2.1499, minLat: 41.3999, maxLon: 2.1503, maxLat: 41.4002))
    #expect(scene.scene.casters.count >= 1)
}

@Test func shadowSetForATargetKeepsOnlyCastersThatReachIt() {
    let scene = ShadowScene(buildings: [building("near", x0: -20, y0: -40, x1: 20, y1: -12, height: 30),
                                        building("far", x0: 200, y0: 200, x1: 220, y1: 220, height: 30),
                                        building("behind", x0: -5, y0: 30, x1: 5, y1: 40, height: 30)],
                            trees: [], origin: origin)
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)  // shadows point north
    let court = LocalBox([LocalPoint(x: -5, y: -10), LocalPoint(x: 5, y: 10)])
    let set = scene.shadowSet(sun: sun, reaching: court)
    #expect(Set(set.casterIndex.compactMap { $0 }).count == 1)   // only the block south of the court reaches it
}

@Test func courtScenesAreBuiltOncePerCourt() throws {
    let pack = try CityPack(directory: fixturePack)
    let cache = CourtSceneCache(pack: pack)
    let court = try #require(try pack.courts().first { $0.id == "way/101" })
    let a = try cache.scene(for: court)
    let b = try cache.scene(for: court)
    #expect(a === b)
    #expect(a.scene.casters.contains { $0.heightM > 0 })   // the roof over way/101 is loaded
}

@Test func zoomedOutStateMatchesCourtScene() throws {
    // a court shaded by a tall block must read as shade whatever the map zoom: state comes from its own scene
    let scene = ShadowScene(buildings: [building("b", x0: -20, y0: -40, x1: 20, y1: -12, height: 30)], trees: [], origin: origin)
    let s = courtSunState(court: openCourt(), scene: scene, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 30), at: utc("2026-06-21T12:00:00"), sunset: nil)
    #expect(s.exposure == .shade)
}

@Test func allPiecesOfABuildingShareOneDistance() {
    let scene = ShadowScene(buildings: [building("b", x0: 100, y0: -10, x1: 120, y1: 10, height: 20)], trees: [], origin: origin)
    let set = scene.shadowSet(sun: SunPosition(azimuthDeg: 180, altitudeDeg: 30))
    let d = pieceDistances(set, scene: scene)
    #expect(d.count == set.polygons.count && Set(d).count == 1)
    #expect(abs(d[0] - 110) < 0.5)
}
