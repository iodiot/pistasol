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
