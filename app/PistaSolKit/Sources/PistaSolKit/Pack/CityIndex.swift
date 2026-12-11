import Foundation

/// The cities the app can show, with where to download each city's pack. One copy ships with the app; a newer one
/// is fetched from the project's GitHub release, so a new city, or new data for one, needs no new app version.
public struct CityIndex: Codable, Sendable {
    /// The highest pack format this app reads (2 added club aliases).
    public static let supportedPackFormat = 2

    public var format: Int
    public var cities: [CityEntry]

    public init(format: Int, cities: [CityEntry]) {
        self.format = format
        self.cities = cities
    }

    /// Cities whose pack this app can read.
    public var usable: [CityEntry] { cities.filter { $0.packFormat <= Self.supportedPackFormat } }

    /// The city whose area holds a place, among those this app can read.
    public func city(at point: GeoPoint) -> CityEntry? {
        usable.first { $0.contains(point) }
    }

    /// Installed cities (id → the version on the phone) that have a newer pack on the list.
    public func updates(installed: [String: String]) -> [CityEntry] {
        usable.filter { entry in installed[entry.id].map { packVersion($0, isOlderThan: entry.version) } ?? false }
    }

    /// The city to download first: the one the person is in, else the list's first.
    public func firstCity(near point: GeoPoint?) -> CityEntry? {
        point.flatMap(city(at:)) ?? usable.first
    }
}

public struct CityEntry: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    /// The country's ISO code ("ES"); lists from before 1.0.3 have none.
    public var country: String?
    /// The pack's version (its manifest's): a downloaded pack older than this is replaced.
    public var version: String
    public var packFormat: Int
    public var center: [Double]
    public var bbox: [Double]
    public var files: [PackFile]

    enum CodingKeys: String, CodingKey {
        case id, name, country, version, center, bbox, files
        case packFormat = "pack_format"
    }

    public init(id: String, name: String, country: String? = nil, version: String, packFormat: Int, center: [Double],
                bbox: [Double], files: [PackFile]) {
        self.id = id; self.name = name; self.country = country; self.version = version
        self.packFormat = packFormat; self.center = center; self.bbox = bbox; self.files = files
    }

    public var totalBytes: Int { files.reduce(0) { $0 + $1.bytes } }

    /// The files to download when the phone already has some (file name → its SHA-256): those that changed.
    public func filesToFetch(have: [String: String]) -> [PackFile] {
        files.filter { have[$0.name]?.lowercased() != $0.sha256.lowercased() }
    }

    public func contains(_ p: GeoPoint) -> Bool {
        bbox.count == 4 && p.lon >= bbox[0] && p.lon <= bbox[2] && p.lat >= bbox[1] && p.lat <= bbox[3]
    }
}

public struct CountryCities: Sendable, Identifiable {
    public var code: String?
    public var cities: [CityEntry]
    public var id: String { code ?? "" }
}

/// The cities of each country together, the countries in the order they first come.
public func byCountry(_ cities: [CityEntry]) -> [CountryCities] {
    var out: [CountryCities] = []
    for city in cities {
        if let i = out.firstIndex(where: { $0.code == city.country }) { out[i].cities.append(city) }
        else { out.append(CountryCities(code: city.country, cities: [city])) }
    }
    return out
}

/// The flag of a country by its two-letter code.
public func countryFlag(_ code: String) -> String? {
    let letters = code.uppercased().unicodeScalars
    guard letters.count == 2, letters.allSatisfy({ ("A"..."Z").contains($0) }) else { return nil }
    return String(String.UnicodeScalarView(letters.compactMap { Unicode.Scalar($0.value - 65 + 0x1F1E6) }))
}

public func countryName(_ code: String, locale: Locale) -> String {
    locale.localizedString(forRegionCode: code) ?? code
}

public struct PackFile: Codable, Sendable, Equatable {
    /// The name the file has in the pack's folder: pack.sqlite, manifest.json or basemap.pmtiles.
    public var name: String
    public var url: URL
    public var bytes: Int
    public var sha256: String
}

/// Pack versions are "<yyyymmdd>.<hour>" with the hour not padded: compared part by part as numbers.
public func packVersion(_ a: String, isOlderThan b: String) -> Bool {
    let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<max(x.count, y.count) {
        let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
        if p != q { return p < q }
    }
    return false
}

/// The day a pack was made, read from its version ("20261211.5").
public func packDay(_ version: String) -> DateComponents? {
    guard let head = version.split(separator: ".").first, head.count == 8, let n = Int(head) else { return nil }
    let day = DateComponents(calendar: Calendar(identifier: .gregorian), year: n / 10_000, month: n / 100 % 100, day: n % 100)
    return day.isValidDate ? day : nil
}
