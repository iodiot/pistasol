import Foundation

/// What the map draws around the courts in view when none is selected: the shade on the ground and the trees.
public struct MapShade: Sendable {
    /// Smooth shapes of shade. `fade` runs from 0 (full strength) to 1 (gone).
    public var shapes: [(outer: [GeoPoint], holes: [[GeoPoint]], fade: Double)] = []
    public var crowns: [(ring: [GeoPoint], fade: Double)] = []
}

/// Shade of the buildings and trees around `courts` that falls inside `view`: full strength within `nearM` of a
/// court, fainter up to `farM`, none beyond. Each building is judged by its middle, so its shade is of one strength.
/// `quick` draws on a coarser grid, for while the time slider moves.
public func mapShade(scene: ShadowScene, sun: SunPosition, courts: [GeoPoint], view: GeoBounds,
                     nearM: Double, farM: Double, quick: Bool = false) -> MapShade {
    guard !courts.isEmpty else { return MapShade() }
    let spots = courts.map(scene.projection.project)
    func distance(_ p: LocalPoint) -> Double {
        spots.reduce(Double.infinity) { min($0, hypot($1.x - p.x, $1.y - p.y)) }
    }
    let box = LocalBox([scene.projection.project(GeoPoint(lon: view.minLon, lat: view.minLat)),
                        scene.projection.project(GeoPoint(lon: view.maxLon, lat: view.maxLat))])
    let middle = LocalPoint(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
    var result = MapShade()

    // a fainter ring around the full-strength shade stands for the fade
    let faint = 0.5
    var close: [[LocalPoint]] = [], distant: [[LocalPoint]] = []
    let set = scene.shadowSet(sun: sun, reaching: box)
    var casterDistance: [Int: Double] = [:]
    for (i, piece) in set.polygons.enumerated() {
        let b = set.boxes[i]
        guard b.maxX >= box.minX, b.minX <= box.maxX, b.maxY >= box.minY, b.minY <= box.maxY else { continue }
        let d: Double
        if let k = set.casterIndex[i] {
            if let known = casterDistance[k] { d = known } else {
                let c = scene.casters[k].box
                d = distance(LocalPoint(x: (c.minX + c.maxX) / 2, y: (c.minY + c.maxY) / 2))
                casterDistance[k] = d
            }
        } else {
            d = distance(LocalPoint(x: (b.minX + b.maxX) / 2, y: (b.minY + b.maxY) / 2))
        }
        if d < nearM { close.append(piece.map { $0 - middle }) } else if d < farM { distant.append(piece.map { $0 - middle }) }
    }
    let half = max(box.maxX - box.minX, box.maxY - box.minY) / 2 + 10
    // a wide view is drawn small: a coarser grid looks the same and keeps up with the time slider
    let cellM = max(1, half / (quick ? 220 : 400))
    let roofs = (close.isEmpty && distant.isEmpty) ? [] : scene.casters
        .filter { $0.box.maxX >= box.minX && $0.box.minX <= box.maxX && $0.box.maxY >= box.minY && $0.box.minY <= box.maxY }
        .map { $0.footprint.map { $0 - middle } }
    for (pieces, fade) in [(distant, faint), (close, 0)] {
        for shape in softShade(pieces, halfExtentM: half, cellM: cellM, roofs: roofs) {
            func place(_ ring: [LocalPoint]) -> [GeoPoint] { ring.map { scene.projection.unproject($0 + middle) } }
            result.shapes.append((place(shape.outer), shape.holes.map(place), fade))
        }
    }
    for tree in scene.trees where box.contains(tree.center) {
        let d = distance(tree.center)
        guard d < farM else { continue }
        let ring = (0..<16).map { i -> GeoPoint in
            let a = Double(i) / 16 * 2 * .pi
            return scene.projection.unproject(tree.center + LocalPoint(x: cos(a) * tree.radiusM, y: sin(a) * tree.radiusM))
        }
        result.crowns.append((ring, d < nearM ? 0 : faint))
    }
    return result
}
