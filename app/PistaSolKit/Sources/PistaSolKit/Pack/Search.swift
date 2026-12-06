import Foundation

public struct SearchHit: Sendable, Equatable {
    public var clubID: String?
    public var courtID: String
    public var title: String
    public var subtitle: String
    public var center: GeoPoint
}

/// Case- and accent-insensitive, forgiving common spellings: "paddle"/"paddel" → "padel", doubled letters collapsed
/// ("Bella" finds "Bela").
private func fold(_ s: String) -> String {
    var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    for variant in ["paddle", "paddel", "padle"] { t = t.replacingOccurrences(of: variant, with: "padel") }
    var out = ""
    for ch in t where out.last != ch || !ch.isLetter { out.append(ch) }
    return out
}

/// Clubs (and lone courts) whose name or address matches; prefix matches before contains, then by name.
public func searchClubsAndCourts(_ query: String, clubs: [Club], courts: [Court]) -> [SearchHit] {
    let q = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
    guard !q.isEmpty else { return [] }
    let firstCourt = Dictionary(courts.compactMap { c in c.clubID.map { ($0, c) } }, uniquingKeysWith: { a, _ in a })
    var scored: [(Int, SearchHit)] = []
    for club in clubs {
        guard let court = firstCourt[club.id] else { continue }
        let name = club.name.map(fold) ?? ""
        let address = club.address.map(fold) ?? ""
        let rank: Int
        if name.hasPrefix(q) { rank = 0 }
        else if name.contains(q) { rank = 1 }
        else if address.contains(q) { rank = 2 }
        else { continue }
        scored.append((rank, SearchHit(clubID: club.id, courtID: court.id, title: club.name ?? "Padel court",
                                       subtitle: club.address ?? "", center: club.center)))
    }
    return scored.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.title < $1.1.title }.map(\.1)
}

/// Distance in metres (haversine).
public func distanceM(_ a: GeoPoint, _ b: GeoPoint) -> Double {
    let r = 6_371_000.0, rad = Double.pi / 180
    let dLat = (b.lat - a.lat) * rad, dLon = (b.lon - a.lon) * rad
    let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * rad) * cos(b.lat * rad) * sin(dLon / 2) * sin(dLon / 2)
    return 2 * r * asin(min(1, sqrt(h)))
}

/// Nearest courts, one per club (its nearest court), closest first.
public func nearbyCourts(from origin: GeoPoint, courts: [Court], limit: Int = 20) -> [(court: Court, distanceM: Double)] {
    var best: [String: (Court, Double)] = [:]
    for c in courts {
        let d = distanceM(origin, c.center)
        let key = c.clubID ?? c.id
        if let cur = best[key], cur.1 <= d { continue }
        best[key] = (c, d)
    }
    return best.values.sorted { $0.1 < $1.1 }.prefix(limit).map { (court: $0.0, distanceM: $0.1) }
}

/// Map filters. Unknown roof status counts as outdoor; "lit only" needs lit == true;
/// "public only" drops only courts explicitly private (access=private/no/customers).
public func filterCourts(_ courts: [Court], outdoorOnly: Bool, litOnly: Bool, publicOnly: Bool) -> [Court] {
    courts.filter { c in
        if outdoorOnly, c.isUnderRoof { return false }
        if litOnly, c.lit != true { return false }
        if publicOnly, ["private", "no", "customers", "members"].contains(c.access ?? "") { return false }
        return true
    }
}

/// Where "near you" is measured from: the user when inside the pack's area, otherwise the map centre.
public func nearbyOrigin(user: GeoPoint?, mapCentre: GeoPoint, bbox: [Double]) -> GeoPoint {
    guard let user, bbox.count == 4,
          user.lon >= bbox[0], user.lon <= bbox[2], user.lat >= bbox[1], user.lat <= bbox[3] else { return mapCentre }
    return user
}
