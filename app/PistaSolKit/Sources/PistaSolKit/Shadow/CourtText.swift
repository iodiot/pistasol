import Foundation

private let compassPoints = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
                             "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]

/// 16-point compass name for a bearing in degrees.
public func compassName(_ degrees: Double) -> String {
    var d = degrees.truncatingRemainder(dividingBy: 360)
    if d < 0 { d += 360 }
    return compassPoints[Int((d / 22.5).rounded()) % 16]
}

/// One line of facts for the court sheet, e.g. "Outdoor · faces 52° NE".
public func courtFactsLine(court: Court) -> String {
    if court.indoor == true { return "Indoor" }
    if court.covered == true { return "Covered" }
    guard court.hasReliableOrientation, let bearing = court.bearingDeg else { return "Orientation unknown" }
    return "Outdoor · faces \(Int(bearing.rounded()))° \(compassName(bearing))"
}

/// Shadows on a court in its own frame: x from end A (-10) to end B (+10), y across (-5…5).
public struct CourtDiagram: Sendable {
    public var cityShadows: [[LocalPoint]]
    public var wallShadows: [[LocalPoint]]
    /// The shade on the court as one set of smooth shapes, in this frame: the same shapes the map draws.
    public var shade: [SoftShadeShape] = []
    /// Sun azimuth relative to the court axis A→B, 0…360 (0 = sun beyond end B).
    public var sunRelativeDeg: Double
    public var sunAltitudeDeg: Double
}

public func courtDiagram(court: Court, scene: ShadowScene, shadowSet: ShadowSet, sun: SunPosition) -> CourtDiagram? {
    guard court.hasReliableOrientation, let bearing = court.bearingDeg else { return nil }
    let (u, v) = courtAxes(bearingDeg: bearing)
    let centre = courtCentre(court, projection: scene.projection)
    func toCourt(_ p: LocalPoint) -> LocalPoint {
        let d = p - centre
        return LocalPoint(x: d.x * u.x + d.y * u.y, y: d.x * v.x + d.y * v.y)
    }
    let reach = 40.0
    let near = LocalBox([centre - LocalPoint(x: reach, y: reach), centre + LocalPoint(x: reach, y: reach)])
    let falls = shadowFallsOnCourt(court, scene: scene, shadowSet: shadowSet)
    var city: [[LocalPoint]] = []
    for i in shadowSet.polygons.indices {
        let b = shadowSet.boxes[i]
        guard b.maxX >= near.minX, b.minX <= near.maxX, b.maxY >= near.minY, b.minY <= near.maxY else { continue }
        guard falls(i) else { continue }
        city.append(shadowSet.polygons[i].map(toCourt))
    }
    let walls = courtWallSegments(court: court, projection: scene.projection)
        .compactMap { wallShadowPolygon($0, sun: sun) }.map { $0.map(toCourt) }
    var rel = (sun.azimuthDeg - bearing).truncatingRemainder(dividingBy: 360)
    if rel < 0 { rel += 360 }
    let shade = courtShade(court: court, scene: scene, shadowSet: shadowSet, sun: sun).map { shape in
        SoftShadeShape(outer: shape.outer.map(toCourt), holes: shape.holes.map { $0.map(toCourt) })
    }
    return CourtDiagram(cityShadows: city, wallShadows: walls, shade: shade, sunRelativeDeg: rel, sunAltitudeDeg: sun.altitudeDeg)
}
