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
        // one pass and no arrays made: every shadow piece gets a box on every step of the time slider
        let first = points.first ?? LocalPoint(x: 0, y: 0)
        var lo = first, hi = first
        for p in points.dropFirst() {
            lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y)
            hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y)
        }
        minX = lo.x; maxX = hi.x; minY = lo.y; maxY = hi.y
    }
    public func meets(_ b: LocalBox) -> Bool { maxX >= b.minX && minX <= b.maxX && maxY >= b.minY && minY <= b.maxY }
    public func contains(_ p: LocalPoint) -> Bool { p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY }
}

/// Sutherland–Hodgman: the part of `subject` (any simple polygon) inside the convex `window`.
public func clip(_ subject: [LocalPoint], to window: [LocalPoint]) -> [LocalPoint] {
    guard subject.count >= 3, window.count >= 3 else { return [] }
    // signed area tells the window's winding; "inside" is on the left for counter-clockwise windows
    var signed = 0.0
    for i in window.indices { let a = window[i], b = window[(i + 1) % window.count]; signed += a.x * b.y - b.x * a.y }
    let ccw = signed > 0
    func inside(_ p: LocalPoint, _ a: LocalPoint, _ b: LocalPoint) -> Bool {
        let cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
        return ccw ? cross >= 0 : cross <= 0
    }
    func intersect(_ p: LocalPoint, _ q: LocalPoint, _ a: LocalPoint, _ b: LocalPoint) -> LocalPoint {
        let a1 = q.y - p.y, b1 = p.x - q.x, c1 = a1 * p.x + b1 * p.y
        let a2 = b.y - a.y, b2 = a.x - b.x, c2 = a2 * a.x + b2 * a.y
        let det = a1 * b2 - a2 * b1
        guard abs(det) > 1e-12 else { return q }
        return LocalPoint(x: (b2 * c1 - b1 * c2) / det, y: (a1 * c2 - a2 * c1) / det)
    }
    var output = subject
    for i in window.indices {
        let a = window[i], b = window[(i + 1) % window.count]
        let input = output
        output = []
        guard let last = input.last else { break }
        var prev = last
        for cur in input {
            if inside(cur, a, b) {
                if !inside(prev, a, b) { output.append(intersect(prev, cur, a, b)) }
                output.append(cur)
            } else if inside(prev, a, b) {
                output.append(intersect(prev, cur, a, b))
            }
            prev = cur
        }
    }
    return output.count >= 3 ? output : []
}
