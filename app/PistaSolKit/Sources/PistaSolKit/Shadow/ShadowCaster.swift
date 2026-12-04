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

/// Shadow of a tree: its canopy circle moved along the shadow vector, joined to the trunk.
public func treeShadowPolygon(center: LocalPoint, heightM: Double, radiusM: Double, sun: SunPosition) -> [LocalPoint]? {
    guard let v = shadowVector(heightM: heightM, sun: sun) else { return nil }
    let tip = center + v
    let circle = (0..<16).map { i -> LocalPoint in
        let a = Double(i) / 16 * 2 * .pi
        return LocalPoint(x: tip.x + cos(a) * radiusM, y: tip.y + sin(a) * radiusM)
    }
    return convexHull(circle + [center])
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
