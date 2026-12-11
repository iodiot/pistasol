import Foundation

/// What a person says is wrong about a court or its club, starting as what the app knows. Sent by email with a block
/// of data that `padelpack fix` turns into the city's overrides.
public struct CourtFix: Sendable, Equatable {
    public enum Place: String, CaseIterable, Sendable { case openAir, underRoof, inHall }

    /// What a club may have on site, as the overrides name it.
    public static let onSiteKinds = ["cafe_on_site", "changing_rooms", "showers", "lockers", "racket_rental", "parking_on_site"]

    // the court
    public var number: String
    public var bearingDeg: Double?
    public var center: GeoPoint
    public var place: Place
    public var lit: Bool?
    public var isPrivate: Bool
    public var notThere = false
    // the club
    public var name: String
    public var phone: String
    public var website: String
    public var openingHours: String
    public var courtsTotal: String
    /// What the club has (true) and has not (false); what nobody knows is left out.
    public var onSite: [String: Bool]
    public var comment = ""

    private let court: String
    private let club: String?
    private let before: Before

    /// What the app knew, to compare with.
    private struct Before: Sendable, Equatable {
        var number: String, bearingDeg: Double?, center: GeoPoint, place: Place, lit: Bool?, isPrivate: Bool, access: String?
        var numberEstimated: Bool
        var name: String, phone: String, website: String, openingHours: String, courtsTotal: String, onSite: [String: Bool]
    }

    public init(court: Court, club: Club?, onSite: Set<String>) {
        self.court = court.id
        self.club = club?.id ?? court.clubID
        number = court.number ?? ""
        bearingDeg = court.bearingDeg
        center = court.center
        place = court.indoor == true ? .inHall : court.covered == true ? .underRoof : .openAir
        lit = court.lit
        isPrivate = court.isPrivate
        name = club?.name ?? ""
        phone = club?.phone ?? ""
        website = Self.bareSite(club?.website ?? "")
        openingHours = club?.openingHours ?? ""
        courtsTotal = club?.courtsTotal.map(String.init) ?? ""
        self.onSite = Dictionary(uniqueKeysWithValues: onSite.filter(Self.onSiteKinds.contains).map { ($0, true) })
        before = Before(number: number, bearingDeg: bearingDeg, center: center, place: place, lit: lit, isPrivate: isPrivate,
                        access: court.access, numberEstimated: court.numberEstimated, name: name, phone: phone, website: club?.website ?? "", openingHours: openingHours,
                        courtsTotal: courtsTotal, onSite: self.onSite)
    }

    // MARK: - What changed

    public enum Value: Sendable, Equatable {
        case none, text(String), number(Double), flag(Bool)

        var json: Any {
            switch self {
            case .none: NSNull()
            case .text(let s): s
            case .number(let n): NSDecimalNumber(string: String(n))   // a Double is written out to its last bit
            case .flag(let b): b
            }
        }
    }

    public struct Change: Sendable, Equatable {
        public enum About: Sendable { case court, club }
        public var about: About
        /// The override's name for it; "hide" for a court that is not there.
        public var field: String
        public var from: Value
        public var to: Value

        public init(about: About, field: String, from: Value, to: Value) {
            self.about = about; self.field = field; self.from = from; self.to = to
        }
    }

    /// An address as people read it, without "https://" and a slash at the end.
    private static func bareSite(_ s: String) -> String {
        var s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        for scheme in ["https://", "http://"] where s.hasPrefix(scheme) { s.removeFirst(scheme.count) }
        if s.hasSuffix("/") { s.removeLast() }
        return s
    }

    /// Nearer than this to where the app had it, the court was not moved.
    private static let moveMinDegrees = 0.00001   // about a metre

    public var changes: [Change] {
        var out: [Change] = []
        func add(_ about: Change.About, _ field: String, _ from: Value, _ to: Value) {
            if from != to { out.append(Change(about: about, field: field, from: from, to: to)) }
        }
        func text(_ s: String) -> Value {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? .none : .text(t)
        }
        func flag(_ b: Bool?) -> Value { b.map(Value.flag) ?? .none }
        func degrees(_ d: Double?) -> Value { d.map { .number($0.rounded()) } ?? .none }

        if notThere { add(.court, "hide", .flag(false), .flag(true)) }
        add(.court, "number", text(before.number), text(number))
        add(.court, "bearing_deg", degrees(before.bearingDeg), degrees(bearingDeg))
        func moved(_ a: Double, _ b: Double) -> Bool { abs(a - b) > Self.moveMinDegrees }
        func place7(_ d: Double) -> Value { .number((d * 1e7).rounded() / 1e7) }
        if moved(before.center.lon, center.lon) { add(.court, "lon", place7(before.center.lon), place7(center.lon)) }
        if moved(before.center.lat, center.lat) { add(.court, "lat", place7(before.center.lat), place7(center.lat)) }
        add(.court, "covered", .flag(before.place == .underRoof), .flag(place == .underRoof))
        add(.court, "indoor", .flag(before.place == .inHall), .flag(place == .inHall))
        add(.court, "lit", flag(before.lit), flag(lit))
        if before.isPrivate != isPrivate {
            add(.court, "access", before.access.map(Value.text) ?? .none, .text(isPrivate ? "private" : "yes"))
        }
        add(.club, "name", text(before.name), text(name))
        add(.club, "phone", text(before.phone), text(phone))
        if Self.bareSite(before.website) != Self.bareSite(website) {
            let site = website.trimmingCharacters(in: .whitespacesAndNewlines)
            add(.club, "website", text(before.website), text(site.isEmpty || site.contains("://") ? site : "https://" + site))
        }
        add(.club, "opening_hours", text(before.openingHours), text(openingHours))
        func count(_ s: String) -> Value { Int(s.trimmingCharacters(in: .whitespaces)).map { .number(Double($0)) } ?? .none }
        add(.club, "courts_total", count(before.courtsTotal), count(courtsTotal))
        for kind in Self.onSiteKinds { add(.club, kind, flag(before.onSite[kind]), flag(onSite[kind])) }
        return out
    }

    public var isWorthSending: Bool {
        !changes.isEmpty || !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - The report

    /// The changes a line each, for the person to see in the email.
    public var summary: String {
        func word(_ v: Value) -> String {
            switch v {
            case .none: "not known"
            case .text(let s): s
            case .number(let n): n == n.rounded() ? String(Int(n)) : String(n)
            case .flag(let b): b ? "yes" : "no"
            }
        }
        return changes.map { "\($0.field.replacingOccurrences(of: "_", with: " ")): \(word($0.from)) → \(word($0.to))" }
            .joined(separator: "\n")
    }

    public static let reportStart = "--- Pista Sol data, please leave as it is ---"
    public static let reportEnd = "--- end ---"

    /// The block of data that ends the email. Set out over many short lines: mail programs break long ones.
    public func report(city: String, pack: String, app: String, system: String, device: String, language: String,
                       sent: Date = .now) -> String {
        func table(_ about: Change.About) -> [String: Any] {
            Dictionary(uniqueKeysWithValues: changes.filter { $0.about == about }
                .map { ($0.field, ["from": $0.from.json, "to": $0.to.json] as [String: Any]) })
        }
        func known(_ v: Any?) -> Any { v ?? NSNull() }
        func text(_ s: String) -> Any { s.isEmpty ? NSNull() : s }
        func number(_ d: Double, _ places: Double) -> Any { Value.number((d * places).rounded() / places).json }
        var clubNow: [String: Any] = [
            "phone": text(before.phone), "website": text(before.website), "opening_hours": text(before.openingHours),
            "courts_total": known(Int(before.courtsTotal)),
        ]
        for kind in Self.onSiteKinds { clubNow[kind] = known(before.onSite[kind]) }
        let d: [String: Any] = [
            "pista_sol_fix": 1, "app": app, "ios": system, "device": device, "language": language, "city": city, "pack": pack,
            "sent": sent.formatted(.iso8601),
            "court": court, "court_number": before.number, "club": known(club), "club_name": before.name,
            "lon": number(before.center.lon, 1e7), "lat": number(before.center.lat, 1e7),
            "bearing_deg": known(before.bearingDeg.map { number($0, 10) }),
            "court_now": ["number_estimated": before.numberEstimated, "covered": before.place == .underRoof,
                          "indoor": before.place == .inHall, "lit": known(before.lit), "access": known(before.access)] as [String: Any],
            "club_now": clubNow,
            "court_changes": table(.court), "club_changes": table(.club),
            "comment": comment.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        let data = (try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        // without the indents, which would triple in a link
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").map { $0.drop { $0 == " " } }
        return Self.reportStart + "\n" + lines.joined(separator: "\n") + "\n" + Self.reportEnd
    }
}
