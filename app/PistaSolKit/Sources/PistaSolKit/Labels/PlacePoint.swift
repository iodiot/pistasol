import Foundation

/// A part of a city with a name, as the basemap has it.
public struct PlacePoint: Sendable, Hashable {
    public var name: String
    /// 0 for a district, 1 for a quarter, 2 for a neighbourhood.
    public var rank: Int
    public var at: GeoPoint

    /// Every named area in a basemap: the bigger first, then by name. They are read from the file's most zoomed-out
    /// tiles, few and whole, and not asked of the map, which knows only the tiles on the screen.
    public static func all(inTiles file: URL) throws -> [PlacePoint] {
        let tiles = try TileFile(file)
        var places: Set<PlacePoint> = []
        for tile in try tiles.mostZoomedOut() { places.formUnion(try points(in: tile)) }
        return withoutRepeats(places.sorted { ($0.rank, $0.name, $0.at.lon, $0.at.lat) < ($1.rank, $1.name, $1.at.lon, $1.at.lat) })
    }

    /// A district often has a quarter of the same name in it: of places within 3 km with one name, the first stays.
    /// Further apart they are different places, such as the centres of two towns.
    static func withoutRepeats(_ places: [PlacePoint]) -> [PlacePoint] {
        var kept: [PlacePoint] = [], byName: [String: [GeoPoint]] = [:]
        for place in places {
            let near = byName[place.name, default: []].contains { other in
                hypot((place.at.lon - other.lon) * cos(other.lat * .pi / 180), place.at.lat - other.lat) * 111_320 < 3000
            }
            if near { continue }
            byName[place.name, default: []].append(place.at)
            kept.append(place)
        }
        return kept
    }

    private static let ranks = ["suburb": 0, "quarter": 1, "neighbourhood": 2]

    /// The "place" layer of a vector tile (Mapbox Vector Tile 2.1).
    private static func points(in tile: TileFile.Tile) throws -> [PlacePoint] {
        var found: [PlacePoint] = []
        var fields = Bytes(tile.data)
        while let (number, value) = try fields.field() {
            guard number == 3, case .bytes(let layer) = value else { continue }
            var name = "", features: [Data] = [], keys: [String] = [], values: [String?] = [], extent = 4096.0
            var parts = Bytes(layer)
            while let (number, value) = try parts.field() {
                switch (number, value) {
                case (1, .bytes(let d)): name = String(decoding: d, as: UTF8.self)
                case (2, .bytes(let d)): features.append(d)
                case (3, .bytes(let d)): keys.append(String(decoding: d, as: UTF8.self))
                case (4, .bytes(let d)): values.append(try text(d))
                case (5, .number(let n)): extent = Double(n)
                default: break
                }
            }
            guard name == "place" else { continue }
            for feature in features {
                var tags: [UInt64] = [], shape: [UInt64] = []
                var parts = Bytes(feature)
                while let (number, value) = try parts.field() {
                    if number == 2, case .bytes(let d) = value { tags = try Bytes.numbers(d) }
                    if number == 4, case .bytes(let d) = value { shape = try Bytes.numbers(d) }
                }
                var about: [String: String] = [:]
                for i in stride(from: 0, to: tags.count - 1, by: 2) where tags[i] < keys.count && tags[i + 1] < values.count {
                    about[keys[Int(tags[i])]] = values[Int(tags[i + 1])]
                }
                guard let rank = ranks[about["class"] ?? ""], let name = about["name"], !name.isEmpty, shape.count >= 3 else { continue }
                // one "move to", then the point; a tile also has the points just outside it, which its neighbour has too
                let x = unzigzag(shape[1]) / extent, y = unzigzag(shape[2]) / extent
                guard (0..<1).contains(x), (0..<1).contains(y) else { continue }
                let across = Double(1 << tile.zoom)
                let lat = atan(sinh(.pi * (1 - 2 * (Double(tile.y) + y) / across))) * 180 / .pi
                found.append(PlacePoint(name: name, rank: rank, at: GeoPoint(lon: (Double(tile.x) + x) / across * 360 - 180, lat: lat)))
            }
        }
        return found
    }

    /// A tile's value, when it is a text.
    private static func text(_ data: Data) throws -> String? {
        var parts = Bytes(data)
        while let (number, value) = try parts.field() {
            if number == 1, case .bytes(let d) = value { return String(decoding: d, as: UTF8.self) }
        }
        return nil
    }

    private static func unzigzag(_ n: UInt64) -> Double { Double(Int64(n >> 1) ^ -Int64(n & 1)) }
}
