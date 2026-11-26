import Foundation

/// Convex hull (Andrew's monotone chain), counter-clockwise, without the closing point.
public func convexHull(_ points: [LocalPoint]) -> [LocalPoint] {
    let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    var pts: [LocalPoint] = []
    pts.reserveCapacity(sorted.count)
    for p in sorted where pts.last != p { pts.append(p) }
    guard pts.count > 2 else { return pts }
    func cross(_ o: LocalPoint, _ a: LocalPoint, _ b: LocalPoint) -> Double {
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
    }
    var lower: [LocalPoint] = []
    for p in pts {
        while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
        lower.append(p)
    }
    var upper: [LocalPoint] = []
    for p in pts.reversed() {
        while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
        upper.append(p)
    }
    return Array(lower.dropLast() + upper.dropLast())
}

/// Even-odd point-in-polygon test. The ring may or may not repeat its first point.
public func contains(_ polygon: [LocalPoint], _ p: LocalPoint) -> Bool {
    guard polygon.count >= 3 else { return false }
    var inside = false
    var j = polygon.count - 1
    for i in 0..<polygon.count {
        let a = polygon[i], b = polygon[j]
        if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
        j = i
    }
    return inside
}

/// Absolute area of a simple polygon (shoelace).
public func area(_ polygon: [LocalPoint]) -> Double {
    guard polygon.count >= 3 else { return 0 }
    var sum = 0.0
    for i in 0..<polygon.count {
        let a = polygon[i], b = polygon[(i + 1) % polygon.count]
        sum += a.x * b.y - b.x * a.y
    }
    return abs(sum) / 2
}

/// Axis-aligned bounds of a polygon, for cheap rejection.
public struct LocalBox: Sendable {
    public var minX, minY, maxX, maxY: Double
    public init(_ points: [LocalPoint]) {
        minX = points.map(\.x).min() ?? 0; maxX = points.map(\.x).max() ?? 0
        minY = points.map(\.y).min() ?? 0; maxY = points.map(\.y).max() ?? 0
    }
    public func contains(_ p: LocalPoint) -> Bool { p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY }
}
