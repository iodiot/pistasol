import Foundation

/// One smooth shadow shape for the map: an outline with the holes inside it (open courtyards).
public struct SoftShadeShape: Sendable {
    public var outer: [LocalPoint]
    public var holes: [[LocalPoint]]
}

/// The shadow pieces around the scene origin turned into a few smooth shapes for drawing.
///
/// The pieces are drawn into a grid of `cellM` cells within `halfExtentM` of the origin, blurred by about
/// `softnessM`, and outlined where the blur reaches half strength. Overlapping and nearly touching shadows
/// merge, sharp tips and notches round off, and straight edges stay where they were. Drawing only: sun and
/// shade on courts are judged from the exact pieces.
public func softShade(_ pieces: [[LocalPoint]], halfExtentM: Double, cellM: Double = 1, softnessM: Double = 1.6,
                      roofs: [[LocalPoint]] = []) -> [SoftShadeShape] {
    guard !pieces.isEmpty, cellM > 0 else { return [] }
    let blurCells = max(1, Int((softnessM / cellM).rounded()))
    let pad = Double(blurCells * 4 + 2) * cellM
    let minX = -halfExtentM - pad, minY = -halfExtentM - pad
    let n = Int(((2 * (halfExtentM + pad)) / cellM).rounded(.up)) + 1
    var grid = [Float](repeating: 0, count: n * n)
    func cx(_ i: Int) -> Double { minX + Double(i) * cellM }
    func cy(_ j: Int) -> Double { minY + Double(j) * cellM }

    // 1. fill every piece (even-odd scanlines through the cell centres), then clear the roofs: a roof is in the sun,
    // and the shade on the ground starts at the building's walls, so it is seen to come from that building
    var xs: [Double] = []
    func fill(_ piece: [LocalPoint], _ value: Float) {
        guard piece.count >= 3 else { return }
        var lo = piece[0], hi = piece[0]
        for p in piece { lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y) }
        let j0 = max(0, Int(((lo.y - minY) / cellM).rounded(.up))), j1 = min(n - 1, Int(((hi.y - minY) / cellM).rounded(.down)))
        guard j0 <= j1 else { return }
        for j in j0...j1 {
            let y = cy(j)
            xs.removeAll(keepingCapacity: true)
            for k in piece.indices {
                let a = piece[k], b = piece[(k + 1) % piece.count]
                if (a.y <= y) != (b.y <= y) { xs.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x)) }
            }
            xs.sort()
            var k = 0
            while k + 1 < xs.count {
                let i0 = max(0, Int(((xs[k] - minX) / cellM).rounded(.up)))
                let i1 = min(n - 1, Int(((xs[k + 1] - minX) / cellM).rounded(.down)))
                if i0 <= i1 { for i in i0...i1 { grid[j * n + i] = value } }
                k += 2
            }
        }
    }
    for piece in pieces { fill(piece, 1) }
    for roof in roofs { fill(roof, 0) }

    // 2. blur: three box blurs each way come close to a Gaussian
    var tmp = [Float](repeating: 0, count: n * n)
    let r = blurCells, w = Float(2 * r + 1)
    func boxRows(_ src: [Float], _ dst: inout [Float]) {
        for j in 0..<n {
            let row = j * n
            var sum: Float = 0
            for i in 0...min(r, n - 1) { sum += src[row + i] }
            for i in 0..<n {
                dst[row + i] = sum / w
                let add = i + r + 1, drop = i - r
                if add < n { sum += src[row + add] }
                if drop >= 0 { sum -= src[row + drop] }
            }
        }
    }
    func boxColumns(_ src: [Float], _ dst: inout [Float]) {
        for i in 0..<n {
            var sum: Float = 0
            for j in 0...min(r, n - 1) { sum += src[j * n + i] }
            for j in 0..<n {
                dst[j * n + i] = sum / w
                let add = j + r + 1, drop = j - r
                if add < n { sum += src[add * n + i] }
                if drop >= 0 { sum -= src[drop * n + i] }
            }
        }
    }
    for _ in 0..<3 { boxRows(grid, &tmp); boxColumns(tmp, &grid) }
    for k in 0..<n { grid[k] = 0; grid[(n - 1) * n + k] = 0; grid[k * n] = 0; grid[k * n + n - 1] = 0 }

    // 3. marching squares at half strength: undirected segments between grid-edge crossings
    let level: Float = 0.5
    var points: [Int: LocalPoint] = [:]
    func hKey(_ i: Int, _ j: Int) -> Int { (j * n + i) * 2 }          // edge (i,j)-(i+1,j)
    func vKey(_ i: Int, _ j: Int) -> Int { (j * n + i) * 2 + 1 }      // edge (i,j)-(i,j+1)
    func crossing(_ key: Int) -> Int {
        if points[key] == nil {
            let idx = key / 2, i = idx % n, j = idx / n
            let a = grid[idx]
            if key % 2 == 0 {
                let b = grid[idx + 1], t = Double((level - a) / (b - a))
                points[key] = LocalPoint(x: cx(i) + t * cellM, y: cy(j))
            } else {
                let b = grid[idx + n], t = Double((level - a) / (b - a))
                points[key] = LocalPoint(x: cx(i), y: cy(j) + t * cellM)
            }
        }
        return key
    }
    var neighbours: [Int: [Int]] = [:]
    func link(_ a: Int, _ b: Int) { neighbours[a, default: []].append(b); neighbours[b, default: []].append(a) }
    for j in 0..<(n - 1) {
        for i in 0..<(n - 1) {
            let bl = grid[j * n + i], br = grid[j * n + i + 1], tr = grid[(j + 1) * n + i + 1], tl = grid[(j + 1) * n + i]
            let c = (bl >= level ? 1 : 0) | (br >= level ? 2 : 0) | (tr >= level ? 4 : 0) | (tl >= level ? 8 : 0)
            if c == 0 || c == 15 { continue }
            let bottom = { crossing(hKey(i, j)) }, top = { crossing(hKey(i, j + 1)) }
            let left = { crossing(vKey(i, j)) }, right = { crossing(vKey(i + 1, j)) }
            let centreIn = (bl + br + tr + tl) / 4 >= level
            switch c {
            case 1, 14: link(left(), bottom())
            case 2, 13: link(bottom(), right())
            case 3, 12: link(left(), right())
            case 4, 11: link(right(), top())
            case 6, 9: link(bottom(), top())
            case 7, 8: link(left(), top())
            case 5:
                if centreIn { link(bottom(), right()); link(left(), top()) } else { link(left(), bottom()); link(right(), top()) }
            case 10:
                if centreIn { link(left(), bottom()); link(right(), top()) } else { link(bottom(), right()); link(left(), top()) }
            default: break
            }
        }
    }

    // 4. chain the segments into closed rings, then simplify them
    var rings: [[LocalPoint]] = []
    var used = Set<Int>()
    for start in neighbours.keys.sorted() where !used.contains(start) {
        var ring: [LocalPoint] = []
        var previous = -1, current = start
        while !used.contains(current) {
            used.insert(current)
            ring.append(points[current]!)
            guard let next = neighbours[current]?.first(where: { $0 != previous && !used.contains($0) }) else { break }
            previous = current
            current = next
        }
        let simplified = simplifyRing(ring, tolerance: cellM * 0.15)
        if simplified.count >= 3, ringArea(simplified) >= cellM * cellM { rings.append(simplified) }
    }

    // 5. a ring inside an odd number of others is a hole of the smallest outline around it
    let areas = rings.map(ringArea)
    var depth = [Int](repeating: 0, count: rings.count)
    for a in rings.indices {
        for b in rings.indices where a != b && areas[b] > areas[a] && contains(rings[b], rings[a][0]) { depth[a] += 1 }
    }
    var shapes: [SoftShadeShape] = []
    var shapeOf: [Int: Int] = [:]
    for a in rings.indices where depth[a] % 2 == 0 {
        shapeOf[a] = shapes.count
        shapes.append(SoftShadeShape(outer: rings[a], holes: []))
    }
    for a in rings.indices where depth[a] % 2 == 1 {
        let owner = rings.indices.filter { depth[$0] == depth[a] - 1 && contains(rings[$0], rings[a][0]) }
            .min { areas[$0] < areas[$1] }
        if let owner, let s = shapeOf[owner] { shapes[s].holes.append(rings[a]) }
    }
    return shapes
}

func ringArea(_ ring: [LocalPoint]) -> Double {
    var a = 0.0
    for i in ring.indices { let p = ring[i], q = ring[(i + 1) % ring.count]; a += p.x * q.y - q.x * p.y }
    return abs(a) / 2
}

/// Douglas–Peucker on a closed ring.
func simplifyRing(_ ring: [LocalPoint], tolerance: Double) -> [LocalPoint] {
    guard ring.count > 8 else { return ring }
    // split at the point farthest from the first, then simplify both halves as open lines
    let far = ring.indices.max { dist2(ring[0], ring[$0]) < dist2(ring[0], ring[$1]) } ?? 0
    let a = simplifyLine(Array(ring[0...far]), tolerance), b = simplifyLine(Array(ring[far...]) + [ring[0]], tolerance)
    return Array(a.dropLast()) + Array(b.dropLast())
}

private func dist2(_ a: LocalPoint, _ b: LocalPoint) -> Double { (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) }

private func simplifyLine(_ line: [LocalPoint], _ tolerance: Double) -> [LocalPoint] {
    guard line.count > 2 else { return line }
    var keep = [Bool](repeating: false, count: line.count)
    keep[0] = true; keep[line.count - 1] = true
    var stack = [(0, line.count - 1)]
    let t2 = tolerance * tolerance
    while let (s, e) = stack.popLast() {
        guard e > s + 1 else { continue }
        let a = line[s], b = line[e]
        let dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy
        var best = -1.0, at = -1
        for k in (s + 1)..<e {
            let p = line[k]
            let d2: Double
            if len2 == 0 { d2 = dist2(p, a) } else {
                let cross = (p.x - a.x) * dy - (p.y - a.y) * dx
                d2 = cross * cross / len2
            }
            if d2 > best { best = d2; at = k }
        }
        if best > t2 { keep[at] = true; stack.append((s, at)); stack.append((at, e)) }
    }
    return line.indices.filter { keep[$0] }.map { line[$0] }
}
