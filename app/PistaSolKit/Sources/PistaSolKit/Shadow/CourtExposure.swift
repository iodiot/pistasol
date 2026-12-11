import Foundation

public enum Exposure: String, Sendable, Equatable {
    case sun, partly, shade, noSun, underRoof, unknown
}

public enum CourtEnd: String, Sendable {
    case a = "A", b = "B"
}

public struct CourtSunState: Sendable, Equatable {
    public var exposure: Exposure
    /// Share of the court in the shadow of buildings and trees (drives the exposure colour).
    public var shadedShare: Double
    /// Share including the court's own walls; glass lets much light through, so this is shown, not used for colour.
    public var shadedShareWithWalls: Double
    public var sunInEyes: CourtEnd?
    public var sunInEyesUntil: Date?
    public var sun: SunPosition
}

public let shadeShareThreshold = 0.6
public let sunShareThreshold = 0.2
public let sunInEyesMaxAltitudeDeg = 35.0
public let sunInEyesMaxAngleDeg = 40.0

/// All shadows for one sun position, computed once and shared by the map and every court.
public struct ShadowSet: Sendable {
    public let polygons: [[LocalPoint]]
    let boxes: [LocalBox]
    /// Index into the scene's casters for building shadows, nil for trees.
    let casterIndex: [Int?]
}

/// Buildings and trees around an area, projected once, ready to cast shadows for any sun position.
public struct ShadowScene: Sendable {
    public let projection: LocalProjection

    struct Caster: Sendable {
        let footprint: [LocalPoint]
        let box: LocalBox
        let heightM: Double
    }
    struct Tree: Sendable {
        let center: LocalPoint
        let heightM: Double
        let radiusM: Double
    }

    let casters: [Caster]
    let trees: [Tree]

    /// Building footprints whose box comes within `m` of the scene's origin, for drawing.
    public func footprints(within m: Double) -> [[LocalPoint]] {
        casters.filter { $0.box.maxX >= -m && $0.box.minX <= m && $0.box.maxY >= -m && $0.box.minY <= m }.map(\.footprint)
    }

    /// Tree crowns within `m` of the scene's origin, for drawing where tree shadows come from.
    public func crowns(within m: Double) -> [(center: LocalPoint, radiusM: Double)] {
        trees.filter { hypot($0.center.x, $0.center.y) <= m }.map { ($0.center, $0.radiusM) }
    }

    public init(buildings: [BuildingFootprint], trees: [TreeCanopy], origin: GeoPoint) {
        let projection = LocalProjection(origin: origin)
        self.projection = projection
        casters = buildings.flatMap { b in
            b.rings.compactMap { ring -> Caster? in
                var pts = ring.map(projection.project)
                if pts.count > 1, pts.first == pts.last { pts.removeLast() }
                guard pts.count >= 3, b.heightM > 0 else { return nil }
                return Caster(footprint: pts, box: LocalBox(pts), heightM: b.heightM)
            }
        }
        self.trees = trees.map { Tree(center: projection.project($0.center), heightM: $0.heightM, radiusM: $0.canopyRadiusM) }
    }

    /// Every building and tree shadow for this sun, in local metres.
    public func shadows(sun: SunPosition) -> [[LocalPoint]] {
        shadowSet(sun: sun).polygons
    }

    public func shadowSet(sun: SunPosition) -> ShadowSet {
        shadowSet(sun: sun, reaching: nil)
    }

    /// Shadows that can reach `target` (a box on this scene's plane); all shadows when `target` is nil.
    public func shadowSet(sun: SunPosition, reaching target: LocalBox?) -> ShadowSet {
        guard sun.isUp else { return ShadowSet(polygons: [], boxes: [], casterIndex: []) }
        var polygons: [[LocalPoint]] = []
        var index: [Int?] = []
        polygons.reserveCapacity(target == nil ? casters.count + trees.count : 16)
        func reaches(_ box: LocalBox, height: Double, pad: Double) -> Bool {
            guard let target, let v = shadowVector(heightM: height, sun: sun) else { return true }
            let minX = min(box.minX, box.minX + v.x) - pad, maxX = max(box.maxX, box.maxX + v.x) + pad
            let minY = min(box.minY, box.minY + v.y) - pad, maxY = max(box.maxY, box.maxY + v.y) + pad
            return maxX >= target.minX && minX <= target.maxX && maxY >= target.minY && minY <= target.maxY
        }
        for (i, c) in casters.enumerated() {
            guard reaches(c.box, height: c.heightM, pad: 0) else { continue }
            for piece in exactShadowPolygons(footprint: c.footprint, heightM: c.heightM, sun: sun) {
                polygons.append(piece)
                index.append(i)
            }
        }
        for t in trees {
            guard reaches(LocalBox([t.center]), height: t.heightM, pad: t.radiusM) else { continue }
            if let s = treeShadowPolygon(center: t.center, heightM: t.heightM, radiusM: t.radiusM, sun: sun) {
                polygons.append(s)
                index.append(nil)
            }
        }
        return ShadowSet(polygons: polygons, boxes: polygons.map(LocalBox.init), casterIndex: index)
    }
}

/// Which end's player faces the sun, if any (the player at A faces towards B and vice versa).
public func sunInEyes(court: Court, sun: SunPosition) -> CourtEnd? {
    guard court.hasReliableOrientation, let bearing = court.bearingDeg,
          sun.isUp, sun.altitudeDeg < sunInEyesMaxAltitudeDeg else { return nil }
    func angle(_ a: Double, _ b: Double) -> Double {
        let d = abs((a - b).truncatingRemainder(dividingBy: 360))
        return d > 180 ? 360 - d : d
    }
    if angle(sun.azimuthDeg, bearing) <= sunInEyesMaxAngleDeg { return .a }
    if angle(sun.azimuthDeg, bearing + 180) <= sunInEyesMaxAngleDeg { return .b }
    return nil
}

/// Sample points covering the court on the scene's plane, or nil when the court's shape is unknown.
func courtSamples(_ court: Court, projection: LocalProjection) -> [LocalPoint]? {
    let centre = courtCentre(court, projection: projection)
    if court.hasReliableOrientation, let bearing = court.bearingDeg {
        let (u, v) = courtAxes(bearingDeg: bearing)
        let length = court.lengthM ?? nominalCourtLengthM, width = court.widthM ?? nominalCourtWidthM
        var points: [LocalPoint] = []
        for i in 0..<20 {
            for j in 0..<10 {
                let along = (Double(i) + 0.5) / 20 - 0.5, across = (Double(j) + 0.5) / 10 - 0.5
                points.append(centre + u * (along * length) + v * (across * width))
            }
        }
        return points
    }
    guard let polygon = court.polygon, polygon.count >= 3 else { return nil }
    let ring = polygon.map(projection.project)
    let box = LocalBox(ring)
    var points: [LocalPoint] = []
    for i in 0..<20 {
        for j in 0..<10 {
            let p = LocalPoint(x: box.minX + (Double(i) + 0.5) / 20 * (box.maxX - box.minX),
                               y: box.minY + (Double(j) + 0.5) / 10 * (box.maxY - box.minY))
            if contains(ring, p) { points.append(p) }
        }
    }
    return points.isEmpty ? [centre] : points
}

/// Sun and shade on a court for a given sun position.
public func courtSunState(court: Court, scene: ShadowScene, sun: SunPosition, at date: Date, sunset: Date?) -> CourtSunState {
    let target = courtSamples(court, projection: scene.projection).map(LocalBox.init)
    return courtSunState(court: court, scene: scene, shadowSet: scene.shadowSet(sun: sun, reaching: target),
                         sun: sun, at: date, sunset: sunset)
}

/// Whether shadow i of the set can fall on the court. The court stands on whatever building lies under its
/// centre (a rooftop, or a podium that the data may cut into several parts): nothing that tall or lower
/// rises above the court, so those buildings cast no shade on it. Trees always count.
func shadowFallsOnCourt(_ court: Court, scene: ShadowScene, shadowSet: ShadowSet) -> (Int) -> Bool {
    let centre = courtCentre(court, projection: scene.projection)
    let standsOnM = scene.casters.lazy
        .filter { $0.box.contains(centre) && contains($0.footprint, centre) }
        .map(\.heightM).max()
    guard let standsOnM else { return { _ in true } }
    return { i in
        guard let c = shadowSet.casterIndex[i] else { return true }
        return scene.casters[c].heightM > standsOnM + courtLevelToleranceM
    }
}

/// Buildings within this height of the one under the court count as level with it.
let courtLevelToleranceM = 0.5

/// Sun and shade on a court using shadows already computed for this sun.
public func courtSunState(court: Court, scene: ShadowScene, shadowSet: ShadowSet, sun: SunPosition,
                          at date: Date, sunset: Date?) -> CourtSunState {
    var state = CourtSunState(exposure: .unknown, shadedShare: 0, shadedShareWithWalls: 0, sunInEyes: nil, sunInEyesUntil: nil, sun: sun)
    if court.isUnderRoof { state.exposure = .underRoof; return state }
    guard let samples = courtSamples(court, projection: scene.projection) else { return state }
    guard sun.isUp else {
        state.exposure = .noSun; state.shadedShare = 1; state.shadedShareWithWalls = 1
        return state
    }

    let courtBox = LocalBox(samples)
    let falls = shadowFallsOnCourt(court, scene: scene, shadowSet: shadowSet)
    let cityShadows = shadowSet.polygons.indices.filter { i in
        let b = shadowSet.boxes[i]
        guard b.maxX >= courtBox.minX, b.minX <= courtBox.maxX, b.maxY >= courtBox.minY, b.minY <= courtBox.maxY else { return false }
        return falls(i)
    }.map { shadowSet.polygons[$0] }
    let wallShadows = courtWallSegments(court: court, projection: scene.projection).compactMap { wallShadowPolygon($0, sun: sun) }
    func shaded(by polygons: [[LocalPoint]]) -> [Bool] {
        let boxes = polygons.map(LocalBox.init)
        return samples.map { p in polygons.indices.contains { boxes[$0].contains(p) && contains(polygons[$0], p) } }
    }
    let byCity = shaded(by: cityShadows), byWalls = shaded(by: wallShadows)
    let n = Double(samples.count)
    state.shadedShare = Double(byCity.filter { $0 }.count) / n
    state.shadedShareWithWalls = Double(zip(byCity, byWalls).filter { $0 || $1 }.count) / n
    // the court's own walls shade it too: a player standing in that shade is in the shade
    let share = state.shadedShareWithWalls
    state.exposure = share > shadeShareThreshold ? .shade : share < sunShareThreshold ? .sun : .partly

    // a player standing in the shade of a building or a tree does not see the sun
    if let end = sunInEyes(court: court, sun: sun), !isShaded(end: end, samples: byCity) {
        state.sunInEyes = end
        let limit = (sunset ?? date.addingTimeInterval(8 * 3600)).addingTimeInterval(600)
        var t = date.addingTimeInterval(300)
        while t <= limit {
            let s = sunPosition(at: t, lat: court.center.lat, lon: court.center.lon)
            if !s.isUp || sunInEyes(court: court, sun: s) != end { state.sunInEyesUntil = t; break }
            t.addTimeInterval(300)
        }
    }
    return state
}

/// Whether buildings and trees shade the half of the court an end's player stands on. The samples run from A to B.
private func isShaded(end: CourtEnd, samples: [Bool]) -> Bool {
    let half = samples.count / 2
    let own = end == .a ? samples.prefix(half) : samples.suffix(half)
    guard !own.isEmpty else { return false }
    return Double(own.filter { $0 }.count) / Double(own.count) > shadeShareThreshold
}

/// Sun and shade on a court at a moment, using the real sun position.
public func courtSunState(court: Court, scene: ShadowScene, at date: Date, sunset: Date?) -> CourtSunState {
    courtSunState(court: court, scene: scene, sun: sunPosition(at: date, lat: court.center.lat, lon: court.center.lon),
                  at: date, sunset: sunset)
}

/// Exposure through the local day in fixed steps, for the sheet's timeline.
public func dayProfile(court: Court, scene: ShadowScene, day: Date, timeZone: TimeZone,
                       step: TimeInterval = 900) -> [(Date, Exposure)] {
    let (start, end) = localDayRange(containing: day, timeZone: timeZone)
    var result: [(Date, Exposure)] = []
    var t = start
    while t < end {
        let sun = sunPosition(at: t, lat: court.center.lat, lon: court.center.lon)
        var state = courtSunState(court: court, scene: scene, sun: sun, at: t, sunset: nil)
        state.sunInEyes = nil
        result.append((t, state.exposure))
        t.addTimeInterval(step)
    }
    return result
}

/// Small squares (one per court sample) where buildings and trees shade the court, for drawing the shade on the map.
public func courtShadeCells(court: Court, scene: ShadowScene, shadowSet: ShadowSet, sun: SunPosition) -> [[GeoPoint]] {
    guard sun.isUp, !court.isUnderRoof, let samples = courtSamples(court, projection: scene.projection) else { return [] }
    // cell edge vectors: along/across the court for a reliable orientation, axis-aligned otherwise
    let du: LocalPoint, dv: LocalPoint
    if court.hasReliableOrientation, let bearing = court.bearingDeg {
        let (u, v) = courtAxes(bearingDeg: bearing)
        du = u * ((court.lengthM ?? nominalCourtLengthM) / 20)
        dv = v * ((court.widthM ?? nominalCourtWidthM) / 10)
    } else {
        let box = LocalBox(samples)
        du = LocalPoint(x: max(0.5, (box.maxX - box.minX) / 19), y: 0)
        dv = LocalPoint(x: 0, y: max(0.5, (box.maxY - box.minY) / 9))
    }
    let courtBox = LocalBox(samples)
    let falls = shadowFallsOnCourt(court, scene: scene, shadowSet: shadowSet)
    let polys = shadowSet.polygons.indices.filter { i in
        let b = shadowSet.boxes[i]
        guard b.maxX >= courtBox.minX, b.minX <= courtBox.maxX, b.maxY >= courtBox.minY, b.minY <= courtBox.maxY else { return false }
        return falls(i)
    }
    let half = (du + dv) * 0.5
    return samples.compactMap { s in
        guard polys.contains(where: { shadowSet.boxes[$0].contains(s) && contains(shadowSet.polygons[$0], s) }) else { return nil }
        let a = s - half
        return [a, a + du, a + du + dv, a + dv].map(scene.projection.unproject)
    }
}

/// The court outline on the scene's plane: the oriented 20 x 10 rectangle when the orientation is known,
/// otherwise the mapped polygon.
func courtOutline(_ court: Court, projection: LocalProjection) -> [LocalPoint]? {
    let centre = courtCentre(court, projection: projection)
    if court.hasReliableOrientation, let bearing = court.bearingDeg {
        let (u, v) = courtAxes(bearingDeg: bearing)
        let hl = (court.lengthM ?? nominalCourtLengthM) / 2, hw = (court.widthM ?? nominalCourtWidthM) / 2
        return [centre - u * hl - v * hw, centre + u * hl - v * hw, centre + u * hl + v * hw, centre - u * hl + v * hw]
    }
    guard let polygon = court.polygon, polygon.count >= 4 else { return nil }
    var ring = polygon.map(projection.project)
    if ring.first == ring.last { ring.removeLast() }
    return convexHull(ring)
}

/// Shade on the court itself, exact: every building/tree shadow piece clipped to the court outline.
public func courtShadePolygons(court: Court, scene: ShadowScene, shadowSet: ShadowSet, sun: SunPosition) -> [[GeoPoint]] {
    guard sun.isUp, !court.isUnderRoof, let outline = courtOutline(court, projection: scene.projection) else { return [] }
    let box = LocalBox(outline)
    let falls = shadowFallsOnCourt(court, scene: scene, shadowSet: shadowSet)
    var out: [[GeoPoint]] = []
    for i in shadowSet.polygons.indices {
        let b = shadowSet.boxes[i]
        guard b.maxX >= box.minX, b.minX <= box.maxX, b.maxY >= box.minY, b.minY <= box.maxY else { continue }
        guard falls(i) else { continue }
        let piece = clip(shadowSet.polygons[i], to: outline)
        if !piece.isEmpty { out.append(piece.map(scene.projection.unproject)) }
    }
    return out
}

/// Distance from the scene origin for every shadow piece: the caster's centre for buildings (so a building's pieces
/// fade together), the piece's own centre for trees.
public func pieceDistances(_ set: ShadowSet, scene: ShadowScene) -> [Double] {
    set.polygons.indices.map { i in
        let c: LocalPoint
        if let k = set.casterIndex[i] {
            let b = scene.casters[k].box
            c = LocalPoint(x: (b.minX + b.maxX) / 2, y: (b.minY + b.maxY) / 2)
        } else {
            let p = set.polygons[i]
            c = p.reduce(LocalPoint(x: 0, y: 0), +) * (1 / Double(p.count))
        }
        return hypot(c.x, c.y)
    }
}

/// Shade the court's own walls cast on it (the back walls and the side glass), clipped to the court: what the
/// court diagram shows, for drawing on the map.
public func courtWallShadePolygons(court: Court, projection: LocalProjection, sun: SunPosition) -> [[GeoPoint]] {
    guard sun.isUp, !court.isUnderRoof, let outline = courtOutline(court, projection: projection) else { return [] }
    return courtWallSegments(court: court, projection: projection).compactMap { wall -> [GeoPoint]? in
        guard let shadow = wallShadowPolygon(wall, sun: sun) else { return nil }
        let piece = clip(shadow, to: outline)
        return piece.count >= 3 ? piece.map(projection.unproject) : nil
    }
}

/// The court as the map draws it: the same rectangle its sun, shade and diagram are worked out for, so the map and
/// the diagram show one court. Nil when the orientation is unknown (the map then draws the mapped shape).
public func courtFootprint(court: Court) -> [GeoPoint]? {
    guard court.hasReliableOrientation else { return nil }
    let projection = LocalProjection(origin: court.center)
    return courtOutline(court, projection: projection)?.map(projection.unproject)
}

/// Fine grid and soft edge for the shade on a court: half a metre of softness rounds corners and notches while a
/// strip of wall shade a metre or two wide keeps its width.
public let courtShadeCellM = 0.25
public let courtShadeSoftnessM = 0.5

/// The shade on a court, on the scene's plane: the shadows that fall on it (buildings and trees, and its own walls)
/// merged into smooth shapes and cut to the court. The map and the court diagram both draw these, so they match.
public func courtShade(court: Court, scene: ShadowScene, shadowSet: ShadowSet, sun: SunPosition) -> [SoftShadeShape] {
    guard sun.isUp, !court.isUnderRoof, let outline = courtOutline(court, projection: scene.projection) else { return [] }
    let box = LocalBox(outline)
    let falls = shadowFallsOnCourt(court, scene: scene, shadowSet: shadowSet)
    var pieces: [[LocalPoint]] = []
    for i in shadowSet.polygons.indices {
        let b = shadowSet.boxes[i]
        guard b.maxX >= box.minX, b.minX <= box.maxX, b.maxY >= box.minY, b.minY <= box.maxY, falls(i) else { continue }
        pieces.append(shadowSet.polygons[i])
    }
    // a wall's shade starts at the wall, on the court's edge: drawn a little past the wall and its ends before
    // smoothing (and cut back to the court after), so the smoothing rounds the shade's inner edge but not the court's
    let margin = 3 * courtShadeSoftnessM
    let middle = LocalPoint(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
    pieces += courtWallSegments(court: court, projection: scene.projection).compactMap { wall -> [LocalPoint]? in
        guard let s = shadowVector(heightM: wall.heightM, sun: sun) else { return nil }
        let wl = hypot(wall.b.x - wall.a.x, wall.b.y - wall.a.y)
        guard wl > 0 else { return nil }
        let along = (wall.b - wall.a) * (1 / wl)
        // out of the court, square to the wall
        var out = LocalPoint(x: along.y, y: -along.x)
        let mid = (wall.a + wall.b) * 0.5 - middle
        if out.x * mid.x + out.y * mid.y < 0 { out = out * -1 }
        // a back wall runs corner to corner; side glass starts at a corner (a) and ends on the court (b)
        let a = wall.a - along * margin, b = wall.heightM >= backWallHeightM ? wall.b + along * margin : wall.b
        return convexHull([a + out * margin, b + out * margin, a + s, b + s])
    }
    guard !pieces.isEmpty else { return [] }
    // softShade works around the origin: move the court there and back
    let c = LocalPoint(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)
    let half = max(box.maxX - box.minX, box.maxY - box.minY) / 2 + 2
    let window = outline.map { $0 - c }
    return softShade(pieces.map { $0.map { $0 - c } }, halfExtentM: half, cellM: courtShadeCellM,
                     softnessM: courtShadeSoftnessM).compactMap { shape in
        let outer = clip(shape.outer, to: window)
        guard outer.count >= 3 else { return nil }
        let holes = shape.holes.map { clip($0, to: window) }.filter { $0.count >= 3 }
        return SoftShadeShape(outer: outer.map { $0 + c }, holes: holes.map { $0.map { $0 + c } })
    }
}
