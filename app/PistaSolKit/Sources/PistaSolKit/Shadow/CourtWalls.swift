import Foundation

public let nominalCourtLengthM = 20.0
public let nominalCourtWidthM = 10.0
public let backWallHeightM = 4.0      // 3 m glass + 1 m mesh
public let sideGlassHeightM = 3.0
public let sideGlassLengthM = 2.0     // glass on each side next to the back walls; the rest is mesh

public struct WallSegment: Sendable {
    public var a: LocalPoint
    public var b: LocalPoint
    public var heightM: Double
}

/// Unit vector along the court from end A to end B, and the perpendicular to its right.
func courtAxes(bearingDeg: Double) -> (along: LocalPoint, across: LocalPoint) {
    let b = bearingDeg * .pi / 180
    return (LocalPoint(x: sin(b), y: cos(b)), LocalPoint(x: cos(b), y: -sin(b)))
}

/// Centre of the court on the local plane: polygon centroid when available, else the stored centre.
func courtCentre(_ court: Court, projection: LocalProjection) -> LocalPoint {
    if let polygon = court.polygon, polygon.count >= 3 {
        let pts = polygon.map(projection.project)
        let ring = pts.first == pts.last ? Array(pts.dropLast()) : pts
        return ring.reduce(LocalPoint(x: 0, y: 0), +) * (1 / Double(ring.count))
    }
    return projection.project(court.center)
}

/// Shadow-casting walls of a padel enclosure; empty when the orientation is not reliable.
public func courtWallSegments(court: Court, projection: LocalProjection) -> [WallSegment] {
    guard court.hasReliableOrientation, let bearing = court.bearingDeg else { return [] }
    let (u, v) = courtAxes(bearingDeg: bearing)
    let centre = courtCentre(court, projection: projection)
    let halfL = (court.lengthM ?? nominalCourtLengthM) / 2, halfW = (court.widthM ?? nominalCourtWidthM) / 2
    var walls: [WallSegment] = []
    for sign in [-1.0, 1.0] {                       // end A (-1) and end B (+1)
        let end = centre + u * (sign * halfL)
        walls.append(WallSegment(a: end - v * halfW, b: end + v * halfW, heightM: backWallHeightM))
        for side in [-1.0, 1.0] {
            let corner = end + v * (side * halfW)
            walls.append(WallSegment(a: corner, b: corner - u * (sign * sideGlassLengthM), heightM: sideGlassHeightM))
        }
    }
    return walls
}

/// Shadow of one wall segment.
public func wallShadowPolygon(_ wall: WallSegment, sun: SunPosition) -> [LocalPoint]? {
    guard let s = shadowVector(heightM: wall.heightM, sun: sun) else { return nil }
    return convexHull([wall.a, wall.b, wall.a + s, wall.b + s])
}
