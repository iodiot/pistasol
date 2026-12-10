import Foundation
import Testing
@testable import PistaSolKit

let proj = LocalProjection(origin: origin)

/// A 20 x 10 court polygon centred on the origin along `bearing`.
func courtPolygon(bearing: Double) -> [GeoPoint] {
    let (u, v) = courtAxes(bearingDeg: bearing)
    let c = LocalPoint(x: 0, y: 0)
    let pts = [c - u * 10 - v * 5, c + u * 10 - v * 5, c + u * 10 + v * 5, c - u * 10 + v * 5]
    return (pts + [pts[0]]).map(proj.unproject)
}

func openCourt(bearing: Double = 0, plausible: Bool = true, covered: Bool? = nil) -> Court {
    var c = court(bearing: bearing, plausible: plausible, polygon: courtPolygon(bearing: bearing))
    c.covered = covered
    return c
}

func building(_ id: String, x0: Double, y0: Double, x1: Double, y1: Double, height: Double) -> BuildingFootprint {
    let ring = [LocalPoint(x: x0, y: y0), LocalPoint(x: x1, y: y0), LocalPoint(x: x1, y: y1), LocalPoint(x: x0, y: y1)]
    return BuildingFootprint(id: id, rings: [ring.map(proj.unproject)], heightM: height, heightSource: "osm_height", isRoof: false)
}

let emptyScene = ShadowScene(buildings: [], trees: [], origin: origin)

@Test func openCourtInSun() {
    let s = courtSunState(court: openCourt(), scene: emptyScene, sun: SunPosition(azimuthDeg: 200, altitudeDeg: 40), at: .now, sunset: nil)
    #expect(s.exposure == .sun && s.shadedShare < 0.2)
}

@Test func tallBuildingSouthShadesCourt() {
    // court runs north-south from y = -10 to 10; a 30 m block just south of it, sun from the south
    let scene = ShadowScene(buildings: [building("b", x0: -20, y0: -40, x1: 20, y1: -12, height: 30)], trees: [], origin: origin)
    let s = courtSunState(court: openCourt(), scene: scene, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 30), at: .now, sunset: nil)
    #expect(s.exposure == .shade && s.shadedShare > 0.6)
}

@Test func rooftopCourtNotShadedByItsOwnBuilding() {
    let scene = ShadowScene(buildings: [building("roof", x0: -15, y0: -15, x1: 15, y1: 15, height: 20)], trees: [], origin: origin)
    let s = courtSunState(court: openCourt(), scene: scene, sun: SunPosition(azimuthDeg: 200, altitudeDeg: 40), at: .now, sunset: nil)
    #expect(s.exposure == .sun)
}

@Test func sunDownMeansNoSun() {
    let s = courtSunState(court: openCourt(), scene: emptyScene, sun: SunPosition(azimuthDeg: 300, altitudeDeg: -5), at: .now, sunset: nil)
    #expect(s.exposure == .noSun && s.sunInEyes == nil)
}

@Test func coveredCourtIsUnderRoof() {
    let s = courtSunState(court: openCourt(covered: true), scene: emptyScene, sun: SunPosition(azimuthDeg: 200, altitudeDeg: 40), at: .now, sunset: nil)
    #expect(s.exposure == .underRoof)
}

@Test func nodeCourtWithoutOrientationIsUnknown() {
    let s = courtSunState(court: court(bearing: nil), scene: emptyScene, sun: SunPosition(azimuthDeg: 200, altitudeDeg: 40), at: .now, sunset: nil)
    #expect(s.exposure == .unknown)
}

@Test func sunInEyesByEnd() {
    let c = openCourt(bearing: 90)  // A west, B east
    #expect(sunInEyes(court: c, sun: SunPosition(azimuthDeg: 270, altitudeDeg: 15)) == .b)
    #expect(sunInEyes(court: c, sun: SunPosition(azimuthDeg: 270, altitudeDeg: 50)) == nil)
    #expect(sunInEyes(court: c, sun: SunPosition(azimuthDeg: 90, altitudeDeg: 10)) == .a)
    #expect(sunInEyes(court: c, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 10)) == nil)
}

@Test func implausibleCourtGetsExposureButNoSunInEyes() {
    let c = openCourt(bearing: 90, plausible: false)
    let s = courtSunState(court: c, scene: emptyScene, sun: SunPosition(azimuthDeg: 270, altitudeDeg: 15), at: .now, sunset: nil)
    #expect(s.exposure == .sun && s.sunInEyes == nil)
}

@Test func sunInEyesUntilIsAFiveMinuteStep() throws {
    var c = openCourt(bearing: 90)
    c.center = GeoPoint(lon: bcn.lon, lat: bcn.lat)
    let start = utc("2026-03-20T16:30:00")
    let sunset = try #require(sunTimes(on: start, lat: bcn.lat, lon: bcn.lon, timeZone: madrid).sunset)
    let state = courtSunState(court: c, scene: emptyScene, at: start, sunset: sunset)
    #expect(state.sunInEyes == .b)
    let until = try #require(state.sunInEyesUntil)
    #expect(until <= sunset.addingTimeInterval(300) && until > start)
    #expect(Int(until.timeIntervalSince(start)) % 300 == 0)
}

@Test func dayProfileCoversTheLocalDay() {
    var c = openCourt()
    c.center = GeoPoint(lon: bcn.lon, lat: bcn.lat)
    let profile = dayProfile(court: c, scene: emptyScene, day: utc("2026-06-21T12:00:00"), timeZone: madrid)
    #expect(profile.count == 96)
    #expect(profile.first?.1 == .noSun && profile.contains { $0.1 == .sun })
}


@Test func wallShadeIsReportedSeparately() {
    let s = courtSunState(court: openCourt(), scene: emptyScene, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 10), at: .now, sunset: nil)
    #expect(s.exposure == .sun)
    #expect(s.shadedShareWithWalls > 0.5)
}

@Test func precomputedShadowSetGivesTheSameState() {
    let scene = ShadowScene(buildings: [building("b", x0: -20, y0: -40, x1: 20, y1: -12, height: 30),
                                        building("roof", x0: -15, y0: -9, x1: 15, y1: 9, height: 10)], trees: [], origin: origin)
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let set = scene.shadowSet(sun: sun)
    #expect(Set(set.casterIndex.compactMap { $0 }).count == 2)
    let t = utc("2026-06-21T12:00:00")
    let direct = courtSunState(court: openCourt(), scene: scene, sun: sun, at: t, sunset: nil)
    let shared = courtSunState(court: openCourt(), scene: scene, shadowSet: set, sun: sun, at: t, sunset: nil)
    #expect(direct == shared && shared.exposure == .shade)
}

@Test func convexHullDropsDuplicates() {
    let pts = [LocalPoint(x: 0, y: 0), LocalPoint(x: 1, y: 0), LocalPoint(x: 1, y: 1), LocalPoint(x: 0, y: 1),
               LocalPoint(x: 0, y: 0), LocalPoint(x: 0.5, y: 0.5)]
    #expect(convexHull(pts).count == 4)
}

@Test func shadeCellsCoverTheShadedPartOfTheCourt() {
    let scene = ShadowScene(buildings: [building("b", x0: -20, y0: -40, x1: 20, y1: -12, height: 30)], trees: [], origin: origin)
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let cells = courtShadeCells(court: openCourt(), scene: scene, shadowSet: scene.shadowSet(sun: sun), sun: sun)
    #expect(cells.count > 120 && cells.count <= 200)
    #expect(cells.allSatisfy { $0.count == 4 })
    // cells tile the 20 x 10 court: each is 1 m x 1 m
    let p = cells[0].map(scene.projection.project)
    #expect(abs(hypot(p[1].x - p[0].x, p[1].y - p[0].y) - 1) < 0.01)
}

@Test func noShadeCellsInTheOpenOrAtNight() {
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    #expect(courtShadeCells(court: openCourt(), scene: emptyScene, shadowSet: emptyScene.shadowSet(sun: sun), sun: sun).isEmpty)
    let night = SunPosition(azimuthDeg: 0, altitudeDeg: -10)
    #expect(courtShadeCells(court: openCourt(), scene: emptyScene, shadowSet: emptyScene.shadowSet(sun: night), sun: night).isEmpty)
}

@Test func shadeOnTheCourtIsClippedToTheCourt() {
    let scene = ShadowScene(buildings: [building("b", x0: -20, y0: -40, x1: 20, y1: -12, height: 30)], trees: [], origin: origin)
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let pieces = courtShadePolygons(court: openCourt(), scene: scene, shadowSet: scene.shadowSet(sun: sun), sun: sun)
    #expect(!pieces.isEmpty)
    let local = pieces.map { $0.map(scene.projection.project) }
    // everything lies on the 20 x 10 court (x ±5, y ±10)
    #expect(local.allSatisfy { $0.allSatisfy { abs($0.x) <= 5.001 && abs($0.y) <= 10.001 } })
    #expect(local.contains { contains($0, LocalPoint(x: 0, y: -8)) })
    #expect(courtShadePolygons(court: openCourt(), scene: emptyScene, shadowSet: emptyScene.shadowSet(sun: sun), sun: sun).isEmpty)
}

/// A court on a 1-floor podium that the cadastre cuts into two parts: one under the centre, one under the south end.
let podium = [building("podium-north", x0: -15, y0: -2, x1: 15, y1: 15, height: 3.2),
              building("podium-south", x0: -15, y0: -15, x1: 15, y1: -2, height: 3.2)]

@Test func podiumCourtNotShadedByTheOtherPartsOfItsPodium() throws {
    let scene = ShadowScene(buildings: podium, trees: [], origin: origin)
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 15)
    let s = courtSunState(court: openCourt(), scene: scene, sun: sun, at: .now, sunset: nil)
    #expect(s.exposure == .sun && s.shadedShare == 0)
    let set = scene.shadowSet(sun: sun)
    #expect(courtShadeCells(court: openCourt(), scene: scene, shadowSet: set, sun: sun).isEmpty)
    #expect(courtShadePolygons(court: openCourt(), scene: scene, shadowSet: set, sun: sun).isEmpty)
    #expect(try #require(courtDiagram(court: openCourt(), scene: scene, shadowSet: set, sun: sun)).cityShadows.isEmpty)
}

@Test func towerBesideAPodiumCourtStillShadesIt() {
    let tower = building("tower", x0: -20, y0: -45, x1: 20, y1: -16, height: 45)
    let scene = ShadowScene(buildings: podium + [tower], trees: [], origin: origin)
    let s = courtSunState(court: openCourt(), scene: scene, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 30), at: .now, sunset: nil)
    #expect(s.exposure == .shade)
}
