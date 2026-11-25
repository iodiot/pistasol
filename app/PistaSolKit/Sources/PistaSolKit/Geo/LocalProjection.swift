import Foundation

/// A point on a local plane in metres: x east, y north.
public struct LocalPoint: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    public static func + (a: LocalPoint, b: LocalPoint) -> LocalPoint { LocalPoint(x: a.x + b.x, y: a.y + b.y) }
    public static func - (a: LocalPoint, b: LocalPoint) -> LocalPoint { LocalPoint(x: a.x - b.x, y: a.y - b.y) }
    public static func * (a: LocalPoint, k: Double) -> LocalPoint { LocalPoint(x: a.x * k, y: a.y * k) }
}

/// Equirectangular projection around an origin; error well under 0.1 % within a few kilometres.
public struct LocalProjection: Sendable {
    public let origin: GeoPoint
    private let metresPerDegLon: Double
    private static let metresPerDegLat = GeoBounds.metresPerDegreeLat

    public init(origin: GeoPoint) {
        self.origin = origin
        metresPerDegLon = Self.metresPerDegLat * cos(origin.lat * .pi / 180)
    }

    public func project(_ p: GeoPoint) -> LocalPoint {
        LocalPoint(x: (p.lon - origin.lon) * metresPerDegLon, y: (p.lat - origin.lat) * Self.metresPerDegLat)
    }

    public func unproject(_ p: LocalPoint) -> GeoPoint {
        GeoPoint(lon: origin.lon + p.x / metresPerDegLon, lat: origin.lat + p.y / Self.metresPerDegLat)
    }
}
