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
    // a high sun: the walls' own shade is a thin strip
    let s = courtSunState(court: openCourt(), scene: emptyScene, sun: SunPosition(azimuthDeg: 200, altitudeDeg: 70), at: .now, sunset: nil)
    #expect(s.exposure == .sun && s.shadedShareWithWalls < 0.2)
}

@Test func theCourtsOwnWallsCountAsShade() {
    // sun at 40° nearly along the court: the 4 m back wall shades almost 5 m of it
    let s = courtSunState(court: openCourt(), scene: emptyScene, sun: SunPosition(azimuthDeg: 200, altitudeDeg: 40), at: .now, sunset: nil)
    #expect(s.shadedShare == 0 && s.exposure == .partly)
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
    #expect(s.shadedShare == 0 && s.exposure != .shade)   // only its own walls' shade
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


@Test func wallShadeIsReportedSeparatelyAndCounts() {
    let s = courtSunState(court: openCourt(), scene: emptyScene, sun: SunPosition(azimuthDeg: 180, altitudeDeg: 10), at: .now, sunset: nil)
    #expect(s.shadedShare == 0)
    #expect(s.shadedShareWithWalls > 0.5 && s.exposure != .sun)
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
    #expect(s.shadedShare == 0)   // the podium's other parts cast nothing on it; only its walls do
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

@Test func theCourtsOwnWallsShadeItOnTheMapToo() {
    // sun from the south at 30°: the 4 m back wall at end A (south) shades about 6.9 m of the court
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let pieces = courtWallShadePolygons(court: openCourt(), projection: emptyScene.projection, sun: sun)
        .map { $0.map(emptyScene.projection.project) }
    #expect(!pieces.isEmpty)
    #expect(pieces.allSatisfy { $0.allSatisfy { abs($0.x) <= 5.001 && abs($0.y) <= 10.001 } })
    #expect(pieces.contains { contains($0, LocalPoint(x: 0, y: -8)) })
    #expect(!pieces.contains { contains($0, LocalPoint(x: 0, y: 0)) })
    #expect(courtWallShadePolygons(court: openCourt(covered: true), projection: emptyScene.projection, sun: sun).isEmpty)
    #expect(courtWallShadePolygons(court: openCourt(), projection: emptyScene.projection,
                                   sun: SunPosition(azimuthDeg: 180, altitudeDeg: -3)).isEmpty)
}

@Test func theMapDrawsTheSameCourtTheShadeIsWorkedOutFor() throws {
    // a court whose mapped shape was half a court: it is drawn as the 20 x 10 court the shade is worked out for
    var c = openCourt(bearing: 55)
    c.lengthM = 20; c.widthM = 10
    let ring = try #require(courtFootprint(court: c))
    let p = LocalProjection(origin: c.center)
    let local = ring.map(p.project)
    #expect(local.count == 4)
    let side = { (a: LocalPoint, b: LocalPoint) in hypot(a.x - b.x, a.y - b.y) }
    #expect(abs(side(local[0], local[1]) - 20) < 0.01 && abs(side(local[1], local[2]) - 10) < 0.01)
    // the long side runs at the court's bearing (55°, from north towards east)
    let along = local[1] - local[0]
    #expect(abs(atan2(along.x, along.y) * 180 / .pi - 55) < 0.5)
    #expect(courtFootprint(court: court(bearing: nil)) == nil)
}

// MARK: one smoothed shade for the map and the diagram

@Test func theCourtShadeIsOneSmoothShapeOnTheCourt() throws {
    // a 30 m block south of the court, sun from the south at 30°: the south part of the court is in its shade
    let scene = ShadowScene(buildings: [building("b", x0: -20, y0: -40, x1: 20, y1: -12, height: 30)], trees: [], origin: origin)
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let shapes = courtShade(court: openCourt(), scene: scene, shadowSet: scene.shadowSet(sun: sun), sun: sun)
    #expect(!shapes.isEmpty)
    // on the 20 x 10 court only (x ±5, y ±10), with a soft outline rather than a few sharp corners
    #expect(shapes.allSatisfy { $0.outer.allSatisfy { abs($0.x) <= 5.01 && abs($0.y) <= 10.01 } })
    #expect(shapes.contains { contains($0.outer, LocalPoint(x: 0, y: -8)) })
}

@Test func aThinWallShadeSurvivesTheSmoothing() {
    // sun high from the south: the 4 m back wall at end A shades a strip of about 2.3 m
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 60)
    let shapes = courtShade(court: openCourt(), scene: emptyScene, shadowSet: emptyScene.shadowSet(sun: sun), sun: sun)
    #expect(shapes.contains { contains($0.outer, LocalPoint(x: 0, y: -9.2)) })
    #expect(!shapes.contains { contains($0.outer, LocalPoint(x: 0, y: -5)) })
}

@Test func theDiagramDrawsTheSameShade() throws {
    let scene = ShadowScene(buildings: [building("b", x0: -20, y0: -40, x1: 20, y1: -12, height: 30)], trees: [], origin: origin)
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let set = scene.shadowSet(sun: sun)
    let onMap = courtShade(court: openCourt(), scene: scene, shadowSet: set, sun: sun)
    let diagram = try #require(courtDiagram(court: openCourt(), scene: scene, shadowSet: set, sun: sun))
    // bearing 0: the court frame's x (A→B) is the scene's y, its y (to the right) is the scene's x
    #expect(diagram.shade.count == onMap.count)
    #expect(zip(diagram.shade, onMap).allSatisfy { d, m in
        zip(d.outer, m.outer).allSatisfy { abs($0.x - $1.y) < 1e-6 && abs($0.y - $1.x) < 1e-6 }
    })
}

@Test func wallShadeReachesTheWallItself() {
    // the shade of the back wall at end A starts at that wall: the smoothing does not lift it off the court's edge
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let shapes = courtShade(court: openCourt(), scene: emptyScene, shadowSet: emptyScene.shadowSet(sun: sun), sun: sun)
    #expect(shapes.contains { contains($0.outer, LocalPoint(x: 0, y: -9.9)) })
    #expect(shapes.contains { contains($0.outer, LocalPoint(x: -4.9, y: -9.9)) })   // right into the corner
}

@Test func sideGlassShadeStaysWhereTheGlassIs() {
    // sun from the east, low: the side glass (2 m from each corner) shades the court's west side next to the ends,
    // but not beside the net
    let sun = SunPosition(azimuthDeg: 90, altitudeDeg: 20)
    let shapes = courtShade(court: openCourt(), scene: emptyScene, shadowSet: emptyScene.shadowSet(sun: sun), sun: sun)
    #expect(!shapes.contains { contains($0.outer, LocalPoint(x: 4.5, y: 0)) })
}

@Test func aWallWhoseShadeFallsOutsideAddsNoneInside() {
    // sun from the south: the wall at end B (north) throws its shade off the court, so none lies along it
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let shapes = courtShade(court: openCourt(), scene: emptyScene, shadowSet: emptyScene.shadowSet(sun: sun), sun: sun)
    #expect(!shapes.contains { contains($0.outer, LocalPoint(x: 0, y: 9.5)) })
}

@Test func noSunInTheEyesOfAPlayerInTheShadeOfABuilding() {
    // A south, B north; a low sun from the north would be in A's eyes, but a tall block north of the court hides it
    let sun = SunPosition(azimuthDeg: 0, altitudeDeg: 20)
    let c = openCourt(bearing: 0)
    #expect(courtSunState(court: c, scene: emptyScene, sun: sun, at: .now, sunset: nil).sunInEyes == .a)
    let tall = ShadowScene(buildings: [building("b", x0: -20, y0: 12, x1: 20, y1: 40, height: 30)], trees: [], origin: origin)
    let shaded = courtSunState(court: c, scene: tall, sun: sun, at: .now, sunset: nil)
    #expect(shaded.exposure == .shade && shaded.sunInEyes == nil && shaded.sunInEyesUntil == nil)
}

@Test func theSunStaysInTheEyesOfAPlayerWhoseOwnHalfIsLit() {
    // the block is low: its shade covers B's half only, and A, who faces the sun, stands in the light
    let sun = SunPosition(azimuthDeg: 0, altitudeDeg: 20)
    let low = ShadowScene(buildings: [building("b", x0: -20, y0: 12, x1: 20, y1: 40, height: 4)], trees: [], origin: origin)
    let s = courtSunState(court: openCourt(bearing: 0), scene: low, sun: sun, at: .now, sunset: nil)
    #expect(s.shadedShare > 0.3 && s.sunInEyes == .a)
}

// MARK: courts on roofs, and single courts

/// A court on a 16 m roof that reaches 20 m around it.
let highRoof = building("roof", x0: -20, y0: -20, x1: 20, y1: 20, height: 16)

@Test func aNeighbourShadesARooftopCourtOnlyByWhatRisesAboveIt() throws {
    // 3 m higher, 10 m south of the court: at 30° its shade is 5 m long and stops short of the court
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let scene = ShadowScene(buildings: [highRoof, building("b", x0: -20, y0: -40, x1: 20, y1: -20, height: 19)], trees: [], origin: origin)
    let set = scene.shadowSet(sun: sun)
    #expect(courtSunState(court: openCourt(), scene: scene, sun: sun, at: .now, sunset: nil).shadedShare == 0)
    #expect(courtSunState(court: openCourt(), scene: scene, shadowSet: set, sun: sun, at: .now, sunset: nil).shadedShare == 0)
    #expect(courtShadePolygons(court: openCourt(), scene: scene, shadowSet: set, sun: sun).isEmpty)
    let diagram = try #require(courtDiagram(court: openCourt(), scene: scene, shadowSet: set, sun: sun))
    #expect(!diagram.cityShadows.contains { contains($0, LocalPoint(x: -9, y: 0)) })
    // 14 m higher: 24 m of shade, over the whole court
    let tall = ShadowScene(buildings: [highRoof, building("b", x0: -20, y0: -40, x1: 20, y1: -20, height: 30 + 10)], trees: [], origin: origin)
    #expect(courtSunState(court: openCourt(), scene: tall, sun: sun, at: .now, sunset: nil).exposure == .shade)
}

@Test func aTreeInTheStreetDoesNotShadeARooftopCourt() {
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let tree = TreeCanopy(id: "t", center: proj.unproject(LocalPoint(x: 0, y: -14)), heightM: 9, canopyRadiusM: 4)
    let onTheRoof = ShadowScene(buildings: [highRoof], trees: [tree], origin: origin)
    #expect(courtSunState(court: openCourt(), scene: onTheRoof, sun: sun, at: .now, sunset: nil).shadedShare == 0)
    let onTheGround = ShadowScene(buildings: [], trees: [tree], origin: origin)
    #expect(courtSunState(court: openCourt(), scene: onTheGround, sun: sun, at: .now, sunset: nil).shadedShare > 0)
}

/// A single court: as long as any, 6 m wide.
func singleCourt() -> Court {
    let ring = [LocalPoint(x: -3, y: -10), LocalPoint(x: 3, y: -10), LocalPoint(x: 3, y: 10), LocalPoint(x: -3, y: 10)]
    var c = openCourt()
    c.polygon = ring.map(proj.unproject)
    c.lengthM = 20; c.widthM = 6
    return c
}

@Test func aSingleCourtsWallsStandOnItsEdges() {
    let walls = courtWallSegments(court: singleCourt(), projection: proj)
    #expect(walls.allSatisfy { abs($0.a.x) <= 3.001 && abs($0.b.x) <= 3.001 })
    #expect(walls.contains { abs(abs($0.a.x) - 3) < 0.01 && $0.heightM == sideGlassHeightM })
}

@Test func theDiagramSaysHowBigTheCourtIs() throws {
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let set = emptyScene.shadowSet(sun: sun)
    let single = try #require(courtDiagram(court: singleCourt(), scene: emptyScene, shadowSet: set, sun: sun))
    #expect(single.lengthM == 20 && single.widthM == 6)
    let double = try #require(courtDiagram(court: openCourt(), scene: emptyScene, shadowSet: set, sun: sun))
    #expect(double.lengthM == 20 && double.widthM == 10)
}
