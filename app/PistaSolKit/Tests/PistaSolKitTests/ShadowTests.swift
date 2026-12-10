import Foundation
import Testing
@testable import PistaSolKit

let origin = GeoPoint(lon: 2.1686, lat: 41.3874)

@Test func projectionOriginAndNorth() {
    let proj = LocalProjection(origin: origin)
    let o = proj.project(origin)
    #expect(abs(o.x) < 1e-9 && abs(o.y) < 1e-9)
    let north = proj.project(GeoPoint(lon: origin.lon, lat: origin.lat + 0.001))
    #expect(abs(north.y - 111.32) < 0.5 && abs(north.x) < 1e-6)
    let p = GeoPoint(lon: 2.17, lat: 41.39)
    let back = proj.unproject(proj.project(p))
    #expect(abs(back.lon - p.lon) < 1e-9 && abs(back.lat - p.lat) < 1e-9)
}

@Test func shadowVectorDirectionAndLength() throws {
    // sun in the south casts the shadow north
    let fromSouth = try #require(shadowVector(heightM: 10, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 45)))
    #expect(abs(fromSouth.x) < 1e-9 && abs(fromSouth.y - 10) < 1e-9)
    // sun in the east casts the shadow west
    let east = try #require(shadowVector(heightM: 10, sun: SunPosition(azimuthDeg: 90, altitudeDeg: 45)))
    #expect(abs(east.x + 10) < 1e-9 && abs(east.y) < 1e-9)
    let low = try #require(shadowVector(heightM: 10, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 0.5)))
    #expect(abs(hypot(low.x, low.y) - maxShadowLengthM) < 1e-9)
    #expect(shadowVector(heightM: 10, sun: SunPosition(azimuthDeg: 180, altitudeDeg: -1)) == nil)
}

@Test func squareBuildingShadow() throws {
    let square = [LocalPoint(x: 0, y: 0), LocalPoint(x: 10, y: 0), LocalPoint(x: 10, y: 10), LocalPoint(x: 0, y: 10)]
    let shadow = try #require(shadowPolygon(footprint: square, heightM: 10, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 45)))
    #expect(abs(area(shadow) - 200) < 1)
    #expect(contains(shadow, LocalPoint(x: 5, y: 15)))
    #expect(!contains(shadow, LocalPoint(x: 5, y: 25)))
    #expect(!contains(shadow, LocalPoint(x: 5, y: -5)))
}

@Test func treeShadowIsTheCanopyEllipse() throws {
    // 10 m tree, 3 m canopy radius: the canopy centre sits 7 m up; sun from the south at 45°.
    // Its shadow is an ellipse centred 7 m north, 3 m across and 3 / sin 45° ≈ 4.2 m along the shadow.
    let s = try #require(treeShadowPolygon(center: LocalPoint(x: 0, y: 0), heightM: 10, radiusM: 3,
                                            sun: SunPosition(azimuthDeg: 180, altitudeDeg: 45)))
    #expect(contains(s, LocalPoint(x: 0, y: 7)) && contains(s, LocalPoint(x: 2.8, y: 7)))
    #expect(contains(s, LocalPoint(x: 0, y: 11)) && !contains(s, LocalPoint(x: 0, y: 11.6)))
    #expect(!contains(s, LocalPoint(x: 3.2, y: 7)))
    #expect(contains(s, LocalPoint(x: 0, y: 0.5)))   // the shadow grows from the trunk
    #expect(!contains(s, LocalPoint(x: 1.5, y: 0.5)))  // narrow at the trunk
}

@Test func lowSunTreeShadowGrowsFromTheTrunk() throws {
    let s = try #require(treeShadowPolygon(center: LocalPoint(x: 0, y: 0), heightM: 10, radiusM: 3,
                                            sun: SunPosition(azimuthDeg: 180, altitudeDeg: 10)))
    // the canopy shadow lies about 40 m out, stretched to about 17 m each way along the shadow
    #expect(contains(s, LocalPoint(x: 0, y: 40)) && contains(s, LocalPoint(x: 0, y: 24)))
    // and the trunk's shadow joins it to the tree: a narrow neck, never a shadow floating away from its tree
    #expect(contains(s, LocalPoint(x: 0, y: 0.5)) && contains(s, LocalPoint(x: 0, y: 10)))
    #expect(!contains(s, LocalPoint(x: 2, y: 10)))
}

func court(bearing: Double?, plausible: Bool = true, polygon: [GeoPoint]? = nil) -> Court {
    Court(id: "way/1", clubID: nil, polygon: polygon, center: origin, bearingDeg: bearing, lengthM: 20, widthM: 10,
          plausible: plausible, surface: nil, lit: nil, indoor: nil, covered: nil, access: nil, fee: nil, verified: false)
}

@Test func courtWallsForNorthSouthCourt() {
    let walls = courtWallSegments(court: court(bearing: 0), projection: LocalProjection(origin: origin))
    let back = walls.filter { $0.heightM == backWallHeightM }
    let side = walls.filter { $0.heightM == sideGlassHeightM }
    #expect(back.count == 2 && side.count == 4)
    for w in back { #expect(abs(hypot(w.b.x - w.a.x, w.b.y - w.a.y) - 10) < 0.01) }
    for w in side { #expect(abs(hypot(w.b.x - w.a.x, w.b.y - w.a.y) - 2) < 0.01) }
    #expect(back.allSatisfy { abs(abs($0.a.y) - 10) < 0.01 })
}

@Test func noWallsWithoutReliableOrientation() {
    let proj = LocalProjection(origin: origin)
    #expect(courtWallSegments(court: court(bearing: nil), projection: proj).isEmpty)
    #expect(courtWallSegments(court: court(bearing: 30, plausible: false), projection: proj).isEmpty)
}

@Test func exactShadowKeepsTheCourtyardOfAUShapedBuilding() {
    // U open to the north: courtyard x 10…20, y 10…30; sun from the north-east, high, so the courtyard stays lit
    let u = [LocalPoint(x: 0, y: 0), LocalPoint(x: 30, y: 0), LocalPoint(x: 30, y: 30), LocalPoint(x: 20, y: 30),
             LocalPoint(x: 20, y: 10), LocalPoint(x: 10, y: 10), LocalPoint(x: 10, y: 30), LocalPoint(x: 0, y: 30)]
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 70)     // from the south: shadows go north, ~3.6 m for 10 m
    let pieces = exactShadowPolygons(footprint: u, heightM: 10, sun: sun)
    let courtyard = LocalPoint(x: 15, y: 25)
    #expect(!pieces.contains { contains($0, courtyard) })
    #expect(contains(convexHull(u), courtyard))                 // the old hull would have filled it
    #expect(pieces.contains { contains($0, LocalPoint(x: 5, y: 32)) })   // shade north of the west wing
}

@Test func exactShadowIsEmptyWhenTheSunIsDown() {
    let sq = [LocalPoint(x: 0, y: 0), LocalPoint(x: 10, y: 0), LocalPoint(x: 10, y: 10), LocalPoint(x: 0, y: 10)]
    #expect(exactShadowPolygons(footprint: sq, heightM: 10, sun: SunPosition(azimuthDeg: 0, altitudeDeg: -3)).isEmpty)
}

@Test func clippingToAConvexWindow() {
    let square = [LocalPoint(x: 0, y: 0), LocalPoint(x: 10, y: 0), LocalPoint(x: 10, y: 10), LocalPoint(x: 0, y: 10)]
    let window = [LocalPoint(x: 5, y: -5), LocalPoint(x: 20, y: -5), LocalPoint(x: 20, y: 20), LocalPoint(x: 5, y: 20)]
    let c = clip(square, to: window)
    #expect(abs(area(c) - 50) < 1e-9)
    #expect(clip(square, to: [LocalPoint(x: 30, y: 30), LocalPoint(x: 40, y: 30), LocalPoint(x: 40, y: 40)]).isEmpty)
}
