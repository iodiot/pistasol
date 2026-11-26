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
