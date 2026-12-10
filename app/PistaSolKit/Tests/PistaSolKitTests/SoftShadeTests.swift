import Foundation
import Testing
@testable import PistaSolKit

private func square(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [LocalPoint] {
    [LocalPoint(x: x0, y: y0), LocalPoint(x: x1, y: y0), LocalPoint(x: x1, y: y1), LocalPoint(x: x0, y: y1)]
}

private func area(_ ring: [LocalPoint]) -> Double {
    var a = 0.0
    for i in ring.indices { let p = ring[i], q = ring[(i + 1) % ring.count]; a += p.x * q.y - q.x * p.y }
    return abs(a) / 2
}

private func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> [LocalPoint] {
    (0..<24).map { i in let a = Double(i) / 24 * 2 * .pi; return LocalPoint(x: cx + cos(a) * rx, y: cy + sin(a) * ry) }
}

@Test func softShadeOfASquareKeepsItsSizeAndRoundsItsCorners() throws {
    let shapes = softShade([square(-10, -10, 10, 10)], halfExtentM: 40)
    let s = try #require(shapes.first)
    #expect(shapes.count == 1 && s.holes.isEmpty)
    #expect(abs(area(s.outer) - 400) < 25)
    #expect(contains(s.outer, LocalPoint(x: 9, y: 0)) && !contains(s.outer, LocalPoint(x: 11, y: 0)))
    #expect(!contains(s.outer, LocalPoint(x: 9.7, y: 9.7)))   // the corner is rounded off
}

@Test func overlappingOvalsBecomeOneShape() {
    let shapes = softShade([ellipse(0, 0, 4, 2.5), ellipse(5, 1, 4, 2.5), ellipse(10, -1, 4, 2.5)], halfExtentM: 40)
    #expect(shapes.count == 1)
}

@Test func aNarrowGapIsBridgedAndAWideOneIsNot() {
    #expect(softShade([square(-20, -5, -0.5, 5), square(0.5, -5, 20, 5)], halfExtentM: 40).count == 1)
    #expect(softShade([square(-30, -5, -10, 5), square(10, -5, 30, 5)], halfExtentM: 40).count == 2)
}

@Test func aCourtyardStaysAHole() throws {
    let wings = [square(-30, -30, 30, -10), square(-30, 10, 30, 30), square(-30, -10, -10, 10), square(10, -10, 30, 10)]
    let shapes = softShade(wings, halfExtentM: 50)
    let s = try #require(shapes.first)
    #expect(shapes.count == 1 && s.holes.count == 1)
    #expect(contains(s.holes[0], LocalPoint(x: 0, y: 0)))
}

@Test func noShadowsNoShapes() {
    #expect(softShade([], halfExtentM: 40).isEmpty)
}

@Test func roofsStayLitSoTheShadowStartsAtTheWall() throws {
    // a 10 m block casting a shadow 20 m to the north: the block itself plus the ground it shades
    let block = square(0, 0, 10, 10)
    let shapes = softShade([block, square(0, 10, 10, 30)], halfExtentM: 50, roofs: [block])
    let s = try #require(shapes.first)
    #expect(shapes.count == 1)
    #expect(!contains(s.outer, LocalPoint(x: 5, y: 5)))      // the roof is in the sun
    #expect(!contains(s.outer, LocalPoint(x: 5, y: 8.5)))
    #expect(contains(s.outer, LocalPoint(x: 5, y: 11.5)))    // the shadow begins right at the wall
    #expect(contains(s.outer, LocalPoint(x: 5, y: 25)))
}

@Test func aSceneHandsOutItsRoofsAndCrownsNearAPoint() {
    let origin = GeoPoint(lon: 2.15, lat: 41.4)
    let p = LocalProjection(origin: origin)
    let near = BuildingFootprint(id: "b", rings: [square(0, 0, 10, 10).map(p.unproject)], heightM: 20,
                                 heightSource: "osm", isRoof: false)
    let far = BuildingFootprint(id: "f", rings: [square(500, 500, 510, 510).map(p.unproject)], heightM: 20,
                                heightSource: "osm", isRoof: false)
    let tree = TreeCanopy(id: "t", center: p.unproject(LocalPoint(x: 30, y: 0)), heightM: 8, canopyRadiusM: 3)
    let scene = ShadowScene(buildings: [near, far], trees: [tree], origin: origin)
    #expect(scene.footprints(within: 100).count == 1)
    let crowns = scene.crowns(within: 100)
    #expect(crowns.count == 1 && abs(crowns[0].center.x - 30) < 0.01 && crowns[0].radiusM == 3)
}
