import Foundation

/// Shadows longer than this are cut (very low sun).
public let maxShadowLengthM = 300.0

/// Offset of the shadow of a point `heightM` above the ground, or nil when the sun is down.
public func shadowVector(heightM: Double, sun: SunPosition) -> LocalPoint? {
    guard sun.isUp, heightM > 0 else { return nil }
    let length = min(heightM / tan(sun.altitudeDeg * .pi / 180), maxShadowLengthM)
    let direction = (sun.azimuthDeg + 180) * .pi / 180
    return LocalPoint(x: sin(direction) * length, y: cos(direction) * length)
}

/// Shadow of a prism: convex hull of the footprint and its translation along the shadow vector.
/// Slightly overestimates concave footprints, which the app labels as an estimate.
public func shadowPolygon(footprint: [LocalPoint], heightM: Double, sun: SunPosition) -> [LocalPoint]? {
    guard footprint.count >= 3, let v = shadowVector(heightM: heightM, sun: sun) else { return nil }
    return convexHull(footprint + footprint.map { $0 + v })
}

/// Shadow of a tree: the shadow of its canopy, taken as a ball of `radiusM` whose centre sits `radiusM` below
/// the top. A ball casts an ellipse, as wide as the ball and stretched along the shadow by 1 / sin(altitude);
/// the trunk's shadow joins it to the tree as a narrow neck, so a shadow always grows from its tree and never
/// floats away from it, however low the sun.
public func treeShadowPolygon(center: LocalPoint, heightM: Double, radiusM: Double, sun: SunPosition) -> [LocalPoint]? {
    let canopyCentreM = max(heightM - radiusM, heightM / 2)
    guard radiusM > 0, let v = shadowVector(heightM: canopyCentreM, sun: sun) else { return nil }
    let length = (v.x * v.x + v.y * v.y).squareRoot()
    guard length > 0 else { return nil }
    let along = LocalPoint(x: v.x / length, y: v.y / length), across = LocalPoint(x: along.y, y: -along.x)
    let stretch = min(radiusM / max(sin(sun.altitudeDeg * .pi / 180), 0.01), maxShadowLengthM / 4)
    let middle = center + v
    let canopy = (0..<24).map { i in
        let a = Double(i) / 24 * 2 * .pi
        return middle + along * (cos(a) * stretch) + across * (sin(a) * radiusM)
    }
    // the trunk and the lowest branches, as a small disc at the foot of the tree
    let foot = min(0.3 * radiusM, 0.8)
    let base = (0..<8).map { i in
        let a = Double(i) / 8 * 2 * .pi
        return center + along * (cos(a) * foot) + across * (sin(a) * foot)
    }
    return convexHull(canopy + base)
}

/// Exact shadow of a prism, as pieces to be drawn opaque: the footprint plus, for every wall, the quad swept by
/// that wall along the shadow vector. Unlike the convex hull this keeps courtyards and L/U shapes right.
public func exactShadowPolygons(footprint: [LocalPoint], heightM: Double, sun: SunPosition) -> [[LocalPoint]] {
    guard footprint.count >= 3, let v = shadowVector(heightM: heightM, sun: sun) else { return [] }
    var pieces: [[LocalPoint]] = [footprint]
    for i in footprint.indices {
        let a = footprint[i], b = footprint[(i + 1) % footprint.count]
        pieces.append([a, b, b + v, a + v])
    }
    return pieces
}
