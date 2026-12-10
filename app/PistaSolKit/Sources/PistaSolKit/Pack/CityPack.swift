import Foundation
import SQLite3

public enum CityPackError: Error, CustomStringConvertible {
    case missing(URL)
    case sqlite(String)
    case badGeometry(String)

    public var description: String {
        switch self {
        case .missing(let url): "city pack not found at \(url.path)"
        case .sqlite(let message): "sqlite: \(message)"
        case .badGeometry(let id): "unreadable geometry for \(id)"
        }
    }
}

/// Read-only access to a city pack directory (pack.sqlite + manifest.json).
public final class CityPack: @unchecked Sendable {
    public let directory: URL
    public let manifest: PackManifest
    private let db: OpaquePointer
    private let lock = NSLock()

    public init(directory: URL) throws {
        let dbURL = directory.appending(path: "pack.sqlite")
        let manifestURL = directory.appending(path: "manifest.json")
        guard FileManager.default.fileExists(atPath: dbURL.path),
              FileManager.default.fileExists(atPath: manifestURL.path) else { throw CityPackError.missing(directory) }
        self.directory = directory
        manifest = try JSONDecoder().decode(PackManifest.self, from: Data(contentsOf: manifestURL))
        var handle: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let handle else {
            throw CityPackError.sqlite("cannot open \(dbURL.path)")
        }
        db = handle
    }

    deinit { sqlite3_close(db) }

    public var timeZone: TimeZone { TimeZone(identifier: manifest.timezone) ?? .current }

    public func courts() throws -> [Court] {
        // packs built before court numbers (a city downloaded earlier) have no number columns
        let numbers = try hasColumn("number", in: "courts") ? "number, number_estimated" : "NULL, NULL"
        return try query("""
            SELECT id, club_id, polygon_geojson, lon, lat, bearing_deg, length_m, width_m, plausible, surface,
                   lit, indoor, covered, access, fee, verified, \(numbers) FROM courts ORDER BY id
            """) { row in
            Court(id: row.text(0)!, clubID: row.text(1), polygon: row.text(2).flatMap(Self.polygonFromGeoJSON),
                  center: GeoPoint(lon: row.double(3)!, lat: row.double(4)!), bearingDeg: row.double(5),
                  lengthM: row.double(6), widthM: row.double(7), plausible: row.bool(8) ?? false,
                  surface: row.text(9), lit: row.bool(10), indoor: row.bool(11), covered: row.bool(12),
                  access: row.text(13), fee: row.bool(14), verified: row.bool(15) ?? false,
                  number: row.text(16), numberEstimated: row.bool(17) ?? false)
        }
    }

    private func hasColumn(_ column: String, in table: String) throws -> Bool {
        try query("SELECT name FROM pragma_table_info('\(table)')") { $0.text(0) }.contains(column)
    }

    public func clubs() throws -> [Club] {
        // packs built before clubs' own court counts have no such columns
        let counts = try hasColumn("courts_total", in: "clubs") ? "courts_total, courts_under_roof" : "NULL, NULL"
        return try query("""
            SELECT id, name, lon, lat, address, phone, website, opening_hours, playtomic_url, note_json, verified, aliases_json,
                   \(counts) FROM clubs ORDER BY id
            """) { row in
            let note = row.text(9).flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) }
            let aliases = row.text(11).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
            return Club(id: row.text(0)!, name: row.text(1), center: GeoPoint(lon: row.double(2)!, lat: row.double(3)!),
                        address: row.text(4), phone: row.text(5), website: row.text(6), openingHours: row.text(7),
                        playtomicURL: row.text(8), note: note, verified: row.bool(10) ?? false, aliases: aliases,
                        courtsTotal: row.double(12).map { Int($0) }, courtsUnderRoof: row.double(13).map { Int($0) })
        }
    }

    public func buildings(in bounds: GeoBounds) throws -> [BuildingFootprint] {
        try query("""
            SELECT b.id, b.footprint_wkb, b.height_m, b.height_source, b.is_roof
            FROM buildings b JOIN buildings_rtree r ON b.rowid = r.rowid
            WHERE r.max_lon >= ? AND r.min_lon <= ? AND r.max_lat >= ? AND r.min_lat <= ? ORDER BY b.rowid
            """, bind: [bounds.minLon, bounds.maxLon, bounds.minLat, bounds.maxLat]) { row in
            let id = row.text(0)!
            guard let rings = WKB.outerRings(row.blob(1)) else { throw CityPackError.badGeometry(id) }
            return BuildingFootprint(id: id, rings: rings, heightM: row.double(2) ?? 0,
                                     heightSource: row.text(3) ?? "default", isRoof: row.bool(4) ?? false)
        }
    }

    public func trees(in bounds: GeoBounds) throws -> [TreeCanopy] {
        try query("""
            SELECT t.id, t.lon, t.lat, t.height_m, t.canopy_radius_m
            FROM trees t JOIN trees_rtree r ON t.rowid = r.rowid
            WHERE r.max_lon >= ? AND r.min_lon <= ? AND r.max_lat >= ? AND r.min_lat <= ?
            """, bind: [bounds.minLon, bounds.maxLon, bounds.minLat, bounds.maxLat]) { row in
            TreeCanopy(id: row.text(0)!, center: GeoPoint(lon: row.double(1)!, lat: row.double(2)!),
                       heightM: row.double(3) ?? 0, canopyRadiusM: row.double(4) ?? 0)
        }
    }

    /// Amenities around and at a club; empty for packs built before the table existed.
    public func amenities(clubID: String) throws -> [Amenity] {
        let exists = try query("SELECT count(*) FROM sqlite_master WHERE type='table' AND name='club_amenities'") { $0.double(0) ?? 0 }
        guard (exists.first ?? 0) > 0 else { return [] }
        return try query("SELECT kind, count, nearest_m, source FROM club_amenities WHERE club_id = ? ORDER BY nearest_m",
                         text: [clubID]) { row in
            Amenity(kind: row.text(0) ?? "", count: Int(row.double(1) ?? 0), nearestM: row.double(2) ?? 0, source: row.text(3) ?? "osm")
        }
    }

    // MARK: - SQLite plumbing

    struct Row {
        let stmt: OpaquePointer
        func isNull(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }
        func text(_ i: Int32) -> String? { isNull(i) ? nil : String(cString: sqlite3_column_text(stmt, i)) }
        func double(_ i: Int32) -> Double? { isNull(i) ? nil : sqlite3_column_double(stmt, i) }
        func bool(_ i: Int32) -> Bool? { isNull(i) ? nil : sqlite3_column_int(stmt, i) != 0 }
        func blob(_ i: Int32) -> Data {
            guard !isNull(i), let p = sqlite3_column_blob(stmt, i) else { return Data() }
            return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, i)))
        }
    }

    private func query<T>(_ sql: String, bind: [Double] = [], text: [String] = [], _ make: (Row) throws -> T) throws -> [T] {
        lock.lock()
        defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw CityPackError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        for (i, value) in bind.enumerated() { sqlite3_bind_double(stmt, Int32(i + 1), value) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, value) in text.enumerated() { sqlite3_bind_text(stmt, Int32(bind.count + i + 1), value, -1, transient) }
        var out: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw CityPackError.sqlite(String(cString: sqlite3_errmsg(db))) }
            out.append(try make(Row(stmt: stmt)))
        }
        return out
    }

    static func polygonFromGeoJSON(_ json: String) -> [GeoPoint]? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let coords = obj["coordinates"] as? [[[Double]]], let ring = coords.first else { return nil }
        return ring.compactMap { $0.count >= 2 ? GeoPoint(lon: $0[0], lat: $0[1]) : nil }
    }
}

/// Minimal little/big-endian 2D WKB reader for Polygon and MultiPolygon (outer rings only).
enum WKB {
    static func outerRings(_ data: Data) -> [[GeoPoint]]? {
        var reader = Reader(bytes: [UInt8](data))
        return reader.geometry()
    }

    struct Reader {
        let bytes: [UInt8]
        var offset = 0
        var littleEndian = true

        mutating func u8() -> UInt8? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return bytes[offset]
        }

        mutating func u32() -> UInt32? {
            guard offset + 4 <= bytes.count else { return nil }
            var v: UInt32 = 0
            for i in 0..<4 { v |= UInt32(bytes[offset + i]) << (8 * UInt32(littleEndian ? i : 3 - i)) }
            offset += 4
            return v
        }

        mutating func f64() -> Double? {
            guard offset + 8 <= bytes.count else { return nil }
            var v: UInt64 = 0
            for i in 0..<8 { v |= UInt64(bytes[offset + i]) << (8 * UInt64(littleEndian ? i : 7 - i)) }
            offset += 8
            return Double(bitPattern: v)
        }

        mutating func header() -> UInt32? {
            guard let order = u8() else { return nil }
            littleEndian = order == 1
            return u32()
        }

        mutating func polygon() -> [GeoPoint]? {
            guard let ringCount = u32() else { return nil }
            var outer: [GeoPoint]?
            for r in 0..<ringCount {
                guard let n = u32() else { return nil }
                var ring: [GeoPoint] = []
                ring.reserveCapacity(Int(n))
                for _ in 0..<n {
                    guard let x = f64(), let y = f64() else { return nil }
                    ring.append(GeoPoint(lon: x, lat: y))
                }
                if r == 0 { outer = ring }
            }
            return outer
        }

        mutating func geometry() -> [[GeoPoint]]? {
            guard let type = header() else { return nil }
            switch type {
            case 3: return polygon().map { [$0] }
            case 6:
                guard let count = u32() else { return nil }
                var rings: [[GeoPoint]] = []
                for _ in 0..<count {
                    guard header() == 3, let ring = polygon() else { return nil }
                    rings.append(ring)
                }
                return rings
            default: return nil
            }
        }
    }
}
