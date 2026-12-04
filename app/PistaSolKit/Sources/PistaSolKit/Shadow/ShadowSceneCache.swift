import Foundation

/// A shadow scene together with the area it was loaded for.
public final class CachedScene: Sendable {
    public let bounds: GeoBounds
    public let scene: ShadowScene

    init(bounds: GeoBounds, scene: ShadowScene) {
        self.bounds = bounds
        self.scene = scene
    }
}

/// Loads buildings and trees around the viewport with a margin and reuses them while the viewport stays inside.
public final class ShadowSceneCache: @unchecked Sendable {
    /// Extra area loaded around the request so small pans reuse the scene; also covers long shadows into view.
    public static let marginM = 300.0
    private let pack: CityPack
    private let lock = NSLock()
    private var last: CachedScene?

    public init(pack: CityPack) {
        self.pack = pack
    }

    public func scene(for bounds: GeoBounds) throws -> CachedScene {
        lock.lock()
        defer { lock.unlock() }
        if let last, last.bounds.contains(bounds) { return last }
        let loaded = bounds.expanded(byMetres: Self.marginM)
        let origin = GeoPoint(lon: (loaded.minLon + loaded.maxLon) / 2, lat: (loaded.minLat + loaded.maxLat) / 2)
        let scene = ShadowScene(buildings: try pack.buildings(in: loaded), trees: try pack.trees(in: loaded), origin: origin)
        let cached = CachedScene(bounds: loaded, scene: scene)
        last = cached
        return cached
    }
}

/// One small scene per court (buildings and trees around it), built on first use and kept:
/// court colours then do not depend on how far the map is zoomed out.
public final class CourtSceneCache: @unchecked Sendable {
    public static let radiusM = 250.0
    private let pack: CityPack
    private let lock = NSLock()
    private var scenes: [String: CachedScene] = [:]

    public init(pack: CityPack) {
        self.pack = pack
    }

    public func scene(for court: Court) throws -> CachedScene {
        lock.lock()
        if let hit = scenes[court.id] { lock.unlock(); return hit }
        lock.unlock()
        let bounds = GeoBounds(minLon: court.center.lon, minLat: court.center.lat, maxLon: court.center.lon, maxLat: court.center.lat)
            .expanded(byMetres: Self.radiusM)
        let scene = ShadowScene(buildings: try pack.buildings(in: bounds), trees: try pack.trees(in: bounds), origin: court.center)
        let cached = CachedScene(bounds: bounds, scene: scene)
        lock.lock()
        defer { lock.unlock() }
        if let raced = scenes[court.id] { return raced }
        scenes[court.id] = cached
        return cached
    }
}
