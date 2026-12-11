import Foundation
import Testing
@testable import PistaSolKit

private let southSun = SunPosition(azimuthDeg: 180, altitudeDeg: 45)
/// A view `half` metres around a point of the local plane.
private func view(x: Double = 0, y: Double = 0, half: Double = 300) -> GeoBounds {
    let a = proj.unproject(LocalPoint(x: x - half, y: y - half)), b = proj.unproject(LocalPoint(x: x + half, y: y + half))
    return GeoBounds(minLon: a.lon, minLat: a.lat, maxLon: b.lon, maxLat: b.lat)
}

@Test func theMapShowsShadeAroundEveryCourtInView() {
    let scene = ShadowScene(buildings: [building("near", x0: -10, y0: 30, x1: 10, y1: 50, height: 20),
                                        building("far", x0: -10, y0: 400, x1: 10, y1: 420, height: 20)],
                            trees: [], origin: origin)
    let here = proj.unproject(LocalPoint(x: 0, y: 0)), there = proj.unproject(LocalPoint(x: 0, y: 380))
    let one = mapShade(scene: scene, sun: southSun, courts: [here], view: view(half: 500), nearM: 160, farM: 240)
    #expect(one.shapes.count == 1 && one.shapes[0].fade == 0)
    // the block's shade lies north of it, where the scene puts it
    let middle = scene.projection.project(one.shapes[0].outer[0])
    #expect(abs(middle.x) < 30 && middle.y > 40 && middle.y < 80)
    let two = mapShade(scene: scene, sun: southSun, courts: [here, there], view: view(half: 500), nearM: 160, farM: 240)
    #expect(two.shapes.count == 2)
}

@Test func shadeFartherFromTheCourtsIsFainter() {
    let scene = ShadowScene(buildings: [building("b", x0: -10, y0: 190, x1: 10, y1: 210, height: 20)], trees: [], origin: origin)
    let shade = mapShade(scene: scene, sun: southSun, courts: [origin], view: view(), nearM: 160, farM: 240)
    #expect(shade.shapes.count == 1 && shade.shapes[0].fade > 0 && shade.shapes[0].fade < 1)
}

@Test func theMapShowsNoShadeWithoutCourtsOrSun() {
    let scene = ShadowScene(buildings: [building("b", x0: -10, y0: 30, x1: 10, y1: 50, height: 20)],
                            trees: [TreeCanopy(id: "t", center: proj.unproject(LocalPoint(x: 30, y: 0)), heightM: 8, canopyRadiusM: 3)], origin: origin)
    #expect(mapShade(scene: scene, sun: southSun, courts: [], view: view(), nearM: 160, farM: 240).shapes.isEmpty)
    let night = mapShade(scene: scene, sun: SunPosition(azimuthDeg: 180, altitudeDeg: -5), courts: [origin], view: view(), nearM: 160, farM: 240)
    #expect(night.shapes.isEmpty && night.crowns.count == 1)   // the trees stay on the map
}

@Test func shadeOutsideTheViewIsNotDrawn() {
    let scene = ShadowScene(buildings: [building("b", x0: -10, y0: 100, x1: 10, y1: 120, height: 20)], trees: [], origin: origin)
    #expect(mapShade(scene: scene, sun: southSun, courts: [origin], view: view(y: -120, half: 60), nearM: 160, farM: 240).shapes.isEmpty)
}
