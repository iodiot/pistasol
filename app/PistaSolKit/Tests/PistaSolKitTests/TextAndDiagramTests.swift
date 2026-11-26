import Foundation
import Testing
@testable import PistaSolKit

@Test(arguments: [(0.0, "N"), (90.0, "E"), (52.0, "NE"), (247.0, "WSW"), (359.0, "N"), (180.0, "S")])
func compassNames(deg: Double, name: String) {
    #expect(compassName(deg) == name)
}

@Test func courtFactsLines() throws {
    let courts = try CityPack(directory: fixturePack).courts()
    let byID = Dictionary(uniqueKeysWithValues: courts.map { ($0.id, $0) })
    let open = byID["way/102"]!
    #expect(courtFactsLine(court: open) == "Outdoor · faces \(Int(open.bearingDeg!.rounded()))° E")
    #expect(abs(open.bearingDeg! - 90) < 1)
    #expect(courtFactsLine(court: byID["way/101"]!) == "Covered")
    #expect(courtFactsLine(court: byID["node/103"]!) == "Orientation unknown")
}

@Test func diagramShadowsInCourtFrame() throws {
    // north-south court (A south, B north); a tall block south of it, sun from the south
    let scene = ShadowScene(buildings: [building("b", x0: -20, y0: -40, x1: 20, y1: -12, height: 30)], trees: [], origin: origin)
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    let d = try #require(courtDiagram(court: openCourt(), scene: scene, shadowSet: scene.shadowSet(sun: sun), sun: sun))
    #expect(d.cityShadows.contains { contains($0, LocalPoint(x: 0, y: 0)) })
    // walls: at low sun from A's side the A back wall shades the start of the court
    #expect(d.wallShadows.contains { contains($0, LocalPoint(x: -9.5, y: 0)) })
    // sun comes from behind end A: relative azimuth 180 (from B towards A)
    #expect(abs(d.sunRelativeDeg - 180) < 1e-6)
}

@Test func noDiagramWithoutOrientation() {
    let sun = SunPosition(azimuthDeg: 180, altitudeDeg: 30)
    #expect(courtDiagram(court: court(bearing: nil), scene: emptyScene, shadowSet: emptyScene.shadowSet(sun: sun), sun: sun) == nil)
}
