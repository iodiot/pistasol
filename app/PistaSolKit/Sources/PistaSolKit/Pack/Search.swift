import Foundation

public struct SearchHit: Sendable, Equatable {
    public var clubID: String?
    public var courtID: String
    public var title: String
    public var subtitle: String
    public var center: GeoPoint
}

/// Case- and accent-insensitive, forgiving common spellings: "paddle"/"paddel" → "padel", doubled letters collapsed
/// ("Bella" finds "Bela"), apostrophes and the Catalan middle dot dropped ("lets" finds "Let's", "colegi" "Col·legi").
private func fold(_ s: String) -> String {
    var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    t.removeAll { "'’`·.".contains($0) }
    for variant in ["paddle", "paddel", "padle"] { t = t.replacingOccurrences(of: variant, with: "padel") }
    var out = ""
    for ch in t where out.last != ch || !ch.isLetter { out.append(ch) }
    return out
}

/// Little words names skip when people shorten them ("Reial Societat de Tennis" is RST).
private let fillerWords: Set<String> = ["de", "del", "la", "el", "les", "els", "los", "las", "i", "y", "d", "l", "a"]

private func words(_ folded: String) -> [String] {
    folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
}

/// The words of a name with those an apostrophe or a number runs together taken apart: "d'Hebron" is "d", "hebron" and
/// "7Padel" is "7", "padel".
private func apart(_ s: String) -> [String] {
    var t = ""
    for ch in s {
        if "'’`".contains(ch) { t.append(" "); continue }
        if let last = t.last, ch.isLetter && last.isNumber || ch.isNumber && last.isLetter { t.append(" ") }
        t.append(ch)
    }
    return words(fold(t))
}

/// Every word of the query matches the text: as the start of one of its words ("montj" → "Montjuïc"), or as the
/// initials of words in a row, little words skipped ("cn" → "Club Natació", "cem" → "Complex Esportiu Municipal").
private func wordsMatch(_ query: [String], _ folded: String) -> Bool {
    let all = words(folded)
    guard !all.isEmpty else { return false }
    let content = all.filter { !fillerWords.contains($0) && $0.first?.isLetter == true }
    let initials = content.compactMap(\.first)
    return query.allSatisfy { q in
        if all.contains(where: { $0.hasPrefix(q) }) { return true }
        guard q.count >= 2, q.count <= initials.count, q.allSatisfy(\.isLetter) else { return false }
        let letters = Array(q)
        return (0...(initials.count - letters.count)).contains { start in
            Array(initials[start..<(start + letters.count)]) == letters
        }
    }
}

/// Clubs (and lone courts) whose name, another name people know them by, or address matches. The whole query at the
/// start of the name comes first; then names whose every query word matches (a word's start, or initials such as CN
/// or CEM); then other names; then addresses. A hit found by another name is titled with it, the club's own name
/// beneath.
public func searchClubsAndCourts(_ query: String, clubs: [Club], courts: [Court]) -> [SearchHit] {
    let q = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
    guard !q.isEmpty else { return [] }
    let qWords = words(q)
    guard !qWords.isEmpty else { return [] }
    let qApart = apart(query)
    func matches(_ text: String) -> Bool {
        let folded = fold(text)
        return folded.contains(q) || wordsMatch(qWords, folded) || wordsMatch(qApart, apart(text).joined(separator: " "))
    }
    let firstCourt = Dictionary(courts.compactMap { c in c.clubID.map { ($0, c) } }, uniquingKeysWith: { a, _ in a })
    var scored: [(Int, SearchHit)] = []
    for club in clubs {
        guard let court = firstCourt[club.id] else { continue }
        let name = club.name.map(fold) ?? ""
        let title = club.name ?? "Padel court"
        var hit = SearchHit(clubID: club.id, courtID: court.id, title: title, subtitle: club.address ?? "", center: club.center)
        let rank: Int
        if name.hasPrefix(q) { rank = 0 }
        else if matches(club.name ?? "") { rank = 1 }
        else if let alias = club.aliases.first(where: { fold($0).hasPrefix(q) }) ?? club.aliases.first(where: matches) {
            rank = fold(alias).hasPrefix(q) ? 0 : 1
            // a named club shows the name that was searched for, its own beneath; an unnamed one the place it is in
            if club.name != nil { hit.title = alias; hit.subtitle = title } else { hit.subtitle = alias }
        }
        else if matches(club.address ?? "") { rank = 2 }
        else { continue }
        scored.append((rank, hit))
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
/// "public only" drops only courts explicitly private (access=private/residents/no/customers/members).
public func filterCourts(_ courts: [Court], outdoorOnly: Bool, litOnly: Bool, publicOnly: Bool) -> [Court] {
    courts.filter { c in
        if outdoorOnly, c.isUnderRoof { return false }
        if litOnly, c.lit != true { return false }
        if publicOnly, c.isPrivate || ["customers", "members"].contains(c.access ?? "") { return false }
        return true
    }
}

/// Where "near you" is measured from: the user when inside the pack's area, otherwise the map centre.
public func nearbyOrigin(user: GeoPoint?, mapCentre: GeoPoint, bbox: [Double]) -> GeoPoint {
    guard let user, bbox.count == 4,
          user.lon >= bbox[0], user.lon <= bbox[2], user.lat >= bbox[1], user.lat <= bbox[3] else { return mapCentre }
    return user
}
