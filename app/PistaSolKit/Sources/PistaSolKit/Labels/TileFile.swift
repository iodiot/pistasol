import Foundation

/// Reads the tiles of a PMTiles file (version 3, gzip), as far as the place names need it.
struct TileFile {
    struct Tile { let zoom: Int, x: Int, y: Int, data: Data }
    enum Trouble: Error { case notTiles, cutShort, compression }

    private let file: Data
    private let minZoom: Int
    private let root: Range<Int>, leaves: Int, tiles: Int

    init(_ url: URL) throws {
        file = try Data(contentsOf: url, options: .alwaysMapped)
        guard file.count >= 127, file.prefix(7) == Data("PMTiles".utf8), file[7] == 3 else { throw Trouble.notTiles }
        guard file[97] == 2, file[98] == 2 else { throw Trouble.compression }
        let head = file
        func number(_ at: Int) throws -> Int {
            let n = (0..<8).reduce(UInt64(0)) { $0 | UInt64(head[at + $1]) << (8 * UInt64($1)) }
            guard n <= UInt64(head.count) else { throw Trouble.cutShort }
            return Int(n)
        }
        let start = try number(8)
        root = start..<(start + (try number(16)))
        leaves = try number(40)
        tiles = try number(56)
        minZoom = Int(file[100])
        guard minZoom < 25 else { throw Trouble.notTiles }
    }

    func mostZoomedOut() throws -> [Tile] {
        let first = ((1 << (2 * minZoom)) - 1) / 3   // tiles are numbered zoom after zoom
        return try entries(root, in: first..<(first + (1 << (2 * minZoom)))).map { id, range in
            let (x, y) = Self.place(id - first, zoom: minZoom)
            return Tile(zoom: minZoom, x: x, y: y, data: try unpacked(range))
        }
    }

    /// The tiles of `wanted` that a directory lists, by itself or in the directories under it.
    private func entries(_ directory: Range<Int>, in wanted: Range<Int>, depth: Int = 0) throws -> [(id: Int, range: Range<Int>)] {
        guard depth < 4 else { throw Trouble.notTiles }
        let data = try unpacked(directory)
        var bytes = Bytes(data)
        let count = try bytes.int()
        guard count <= data.count else { throw Trouble.cutShort }
        var id = 0
        let ids = try (0..<count).map { _ in id += try bytes.int(); return id }
        let runs = try (0..<count).map { _ in try bytes.int() }
        let lengths = try (0..<count).map { _ in try bytes.int() }
        var offsets: [Int] = []
        for i in 0..<count {
            let n = try bytes.int()
            if n == 0, i == 0 { throw Trouble.notTiles }
            offsets.append(n == 0 ? offsets[i - 1] + lengths[i - 1] : n - 1)   // 0: right after the one before
        }
        var found: [(id: Int, range: Range<Int>)] = []
        for i in 0..<count {
            if runs[i] == 0 {
                let next = i + 1 < count ? ids[i + 1] : Int.max
                guard ids[i] < wanted.upperBound, next > wanted.lowerBound else { continue }
                found += try entries((leaves + offsets[i])..<(leaves + offsets[i] + lengths[i]), in: wanted, depth: depth + 1)
            } else {
                for id in max(ids[i], wanted.lowerBound)..<max(min(ids[i] + runs[i], wanted.upperBound), max(ids[i], wanted.lowerBound)) {
                    found.append((id, (tiles + offsets[i])..<(tiles + offsets[i] + lengths[i])))
                }
            }
        }
        return found
    }

    private func unpacked(_ range: Range<Int>) throws -> Data {
        guard range.upperBound <= file.count, range.count > 18 else { throw Trouble.cutShort }
        let packed = file.subdata(in: range)
        // a plain gzip header is ten bytes; the checksum and the size at the end are eight
        guard packed[0] == 0x1F, packed[1] == 0x8B, packed[3] == 0 else { throw Trouble.compression }
        return try (packed.subdata(in: 10..<(packed.count - 8)) as NSData).decompressed(using: .zlib) as Data
    }

    /// Tiles of one zoom are numbered along a Hilbert curve.
    private static func place(_ number: Int, zoom: Int) -> (x: Int, y: Int) {
        var x = 0, y = 0, t = number
        var s = 1
        while s < 1 << zoom {
            let rx = 1 & (t / 2), ry = 1 & (t ^ rx)
            if ry == 0 {
                if rx == 1 { x = s - 1 - x; y = s - 1 - y }
                swap(&x, &y)
            }
            x += s * rx
            y += s * ry
            t /= 4
            s *= 2
        }
        return (x, y)
    }
}

/// Reads numbers and fields one after another, as Protocol Buffers write them.
struct Bytes {
    enum Value { case number(UInt64), bytes(Data) }

    private let data: Data
    private var at: Data.Index

    init(_ data: Data) { self.data = data; at = data.startIndex }

    mutating func number() throws -> UInt64 {
        var n: UInt64 = 0, shift: UInt64 = 0
        while at < data.endIndex, shift < 64 {
            let byte = data[at]
            at += 1
            n |= UInt64(byte & 0x7F) << shift
            if byte < 0x80 { return n }
            shift += 7
        }
        throw TileFile.Trouble.cutShort
    }

    mutating func int() throws -> Int {
        let n = try number()
        guard n < 1 << 48 else { throw TileFile.Trouble.notTiles }
        return Int(n)
    }

    /// The next field, or nil at the end.
    mutating func field() throws -> (number: Int, value: Value)? {
        guard at < data.endIndex else { return nil }
        let tag = try int()
        switch tag & 7 {
        case 0: return (tag >> 3, .number(try number()))
        case 1: return (tag >> 3, .bytes(try take(8)))
        case 2: return (tag >> 3, .bytes(try take(try int())))
        case 5: return (tag >> 3, .bytes(try take(4)))
        default: throw TileFile.Trouble.notTiles
        }
    }

    private mutating func take(_ count: Int) throws -> Data {
        guard count <= data.endIndex - at else { throw TileFile.Trouble.cutShort }
        defer { at += count }
        return data[at..<(at + count)]
    }

    static func numbers(_ data: Data) throws -> [UInt64] {
        var bytes = Bytes(data), all: [UInt64] = []
        while bytes.at < data.endIndex { all.append(try bytes.number()) }
        return all
    }
}
