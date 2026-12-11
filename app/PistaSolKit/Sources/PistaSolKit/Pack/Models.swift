import Foundation

public struct GeoPoint: Hashable, Sendable {
    public var lon: Double
    public var lat: Double
    public init(lon: Double, lat: Double) { self.lon = lon; self.lat = lat }
}

public struct GeoBounds: Hashable, Sendable {
    public var minLon: Double, minLat: Double, maxLon: Double, maxLat: Double
    public init(minLon: Double, minLat: Double, maxLon: Double, maxLat: Double) {
        self.minLon = minLon; self.minLat = minLat; self.maxLon = maxLon; self.maxLat = maxLat
    }

    public static let metresPerDegreeLat = 111_320.0

    public func expanded(byMetres m: Double) -> GeoBounds {
        let dLat = m / Self.metresPerDegreeLat
        let midLat = (minLat + maxLat) / 2 * .pi / 180
        let dLon = m / (Self.metresPerDegreeLat * cos(midLat))
        return GeoBounds(minLon: minLon - dLon, minLat: minLat - dLat, maxLon: maxLon + dLon, maxLat: maxLat + dLat)
    }

    public func contains(_ other: GeoBounds) -> Bool {
        other.minLon >= minLon && other.maxLon <= maxLon && other.minLat >= minLat && other.maxLat <= maxLat
    }

    public func contains(_ p: GeoPoint) -> Bool {
        p.lon >= minLon && p.lon <= maxLon && p.lat >= minLat && p.lat <= maxLat
    }
}

public struct Court: Identifiable, Sendable {
    public var id: String
    public var clubID: String?
    public var polygon: [GeoPoint]?
    public var center: GeoPoint
    public var bearingDeg: Double?
    public var lengthM: Double?
    public var widthM: Double?
    public var plausible: Bool
    public var surface: String?
    public var lit: Bool?
    public var indoor: Bool?
    public var covered: Bool?
    public var access: String?
    public var fee: Bool?
    public var verified: Bool
    /// The court's number at its club; estimated when it was worked out from the court's place, not mapped.
    public var number: String? = nil
    public var numberEstimated: Bool = false

    public var hasReliableOrientation: Bool { bearingDeg != nil && plausible }
    public var isUnderRoof: Bool { indoor == true || covered == true }
    /// For the people who live there, not for anyone to book.
    public var isPrivate: Bool { ["private", "residents", "no"].contains(access ?? "") }
}

public struct Club: Identifiable, Sendable {
    public var id: String
    public var name: String?
    public var center: GeoPoint
    public var address: String?
    public var phone: String?
    public var website: String?
    public var openingHours: String?
    public var playtomicURL: String?
    public var note: [String: String]?
    public var verified: Bool
    /// Other names people know the club by (the padel operator's, a short name, the park or school it is in).
    public var aliases: [String] = []
    /// How many courts the club has, and how many under a roof, by its own count: the map may show fewer (courts
    /// inside a hall do not show on the aerial photo).
    public var courtsTotal: Int? = nil
    public var courtsUnderRoof: Int? = nil
}

public struct BuildingFootprint: Sendable {
    public var id: String
    public var rings: [[GeoPoint]]  // outer rings only
    public var heightM: Double
    public var heightSource: String
    public var isRoof: Bool
}

public struct TreeCanopy: Sendable {
    public var id: String
    public var center: GeoPoint
    public var heightM: Double
    public var canopyRadiusM: Double
}

public struct PackManifest: Decodable, Sendable {
    public var city: String
    public var name: String
    public var version: String
    public var timezone: String
    public var bbox: [Double]
    public var center: [Double]
    public var sources: [PackSource]
}

public struct PackSource: Decodable, Sendable, Hashable {
    public var name: String
    public var licence: String
    public var date: String
}
