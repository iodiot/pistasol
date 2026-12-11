import Foundation

/// A club's opening hours to edit: groups of days with the same hours. Days in no group are closed.
public struct OpeningWeek: Sendable, Equatable {
    /// Monday is 0 and public holidays are 7.
    public static let holidays = 7

    /// Minutes from midnight; `to` at or before `from` is on the next day, 0 being midnight.
    public struct Range: Sendable, Equatable {
        public var from: Int, to: Int
        public init(from: Int, to: Int) { self.from = from; self.to = to }
    }

    public struct Group: Sendable, Equatable, Identifiable {
        public let id: Int
        public var days: Set<Int>
        public var ranges: [Range]
    }

    public var groups: [Group] = []
    /// Rules on dates ("Dec 25 off"), kept as they were written.
    private var dates: [String] = []
    /// Holidays were said to be closed, rather than not spoken of.
    private var holidaysOff = false

    /// Nil when the text cannot be read; empty for none.
    public init?(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard let rules = openingHoursRules(text) else { return nil }
        var hours: [Int: [Range]] = [:]
        for rule in rules {
            if !rule.dates.isEmpty {
                dates.append([rule.daysSpec, rule.timesSpec].compactMap { $0 }.joined(separator: " "))
                continue
            }
            guard let ranges = Self.ranges(rule.timesSpec) else { return nil }
            var days = rule.daysSpec == nil ? Set(0..<7) : rule.weekdays
            if rule.daysSpec?.split(separator: ",").contains(where: { $0.trimmingCharacters(in: .whitespaces) == "PH" }) == true {
                days.insert(Self.holidays)
            }
            for day in days { hours[day] = ranges }
        }
        holidaysOff = hours[Self.holidays]?.isEmpty == true
        for day in hours.keys.sorted() {
            guard let ranges = hours[day], !ranges.isEmpty else { continue }
            if let i = groups.firstIndex(where: { $0.ranges == ranges }) { groups[i].days.insert(day) }
            else { groups.append(Group(id: groups.count, days: [day], ranges: ranges)) }
        }
    }

    private static func ranges(_ spec: String) -> [Range]? {
        let s = spec.trimmingCharacters(in: .whitespaces).lowercased()
        if s == "24/7" { return [Range(from: 0, to: 0)] }
        if s == "off" || s == "closed" { return [] }
        var out: [Range] = []
        for part in s.split(separator: ",") {
            let ends = part.split(separator: "-").map { $0.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) } }
            guard ends.count == 2, ends.allSatisfy({ $0.count == 2 }) else { return nil }
            out.append(Range(from: ends[0][0] * 60 + ends[0][1], to: (ends[1][0] * 60 + ends[1][1]) % (24 * 60)))
        }
        return out
    }

    /// The weekdays with no hours.
    public var closedDays: Set<Int> { Set(0..<7).subtracting(groups.reduce(into: []) { $0.formUnion($1.days) }) }

    // MARK: - Editing

    /// Puts a day in the group, out of any other, or out of the group it is in.
    public mutating func toggle(_ day: Int, in id: Group.ID) {
        for i in groups.indices {
            if groups[i].id == id, !groups[i].days.contains(day) { groups[i].days.insert(day) } else { groups[i].days.remove(day) }
        }
    }

    /// Hours for the days that have none.
    public mutating func addGroup() {
        groups.append(Group(id: (groups.map(\.id).max() ?? -1) + 1, days: closedDays, ranges: [Range(from: 9 * 60, to: 22 * 60)]))
    }

    public mutating func removeGroup(_ id: Group.ID) { groups.removeAll { $0.id == id } }

    /// Closed for a while in the middle of the day: from two to four where the club is open then, else an hour halfway.
    public mutating func addBreak(in id: Group.ID) {
        guard let i = groups.firstIndex(where: { $0.id == id }), let only = groups[i].ranges.first else { return }
        let end = only.to > only.from ? only.to : only.to + 24 * 60
        var pause = (from: 14 * 60, to: 16 * 60)
        if only.from + 30 > pause.from || pause.to > end - 30 {
            let middle = (only.from + end) / 2 / 30 * 30
            pause = (middle - 30, middle + 30)
            guard pause.from > only.from, pause.to < end else { return }
        }
        groups[i].ranges = [Range(from: only.from, to: pause.from % (24 * 60)), Range(from: pause.to % (24 * 60), to: only.to)]
    }

    public mutating func removeBreak(in id: Group.ID) {
        guard let i = groups.firstIndex(where: { $0.id == id }), let first = groups[i].ranges.first, let last = groups[i].ranges.last else { return }
        groups[i].ranges = [Range(from: first.from, to: last.to)]
    }

    public func hasSameHours(as other: OpeningWeek) -> Bool { text == other.text }

    // MARK: - As text

    /// As `opening_hours` in OpenStreetMap: "Mo-Fr 08:00-22:00; Sa,Su off". Empty when there are none.
    public var text: String {
        var rules = groups.filter { !$0.days.isEmpty }
            .sorted { ($0.days.min() ?? 0) < ($1.days.min() ?? 0) }
            .map { Self.days($0.days) + " " + $0.ranges.map { Self.clock($0.from) + "-" + Self.clock($0.to, end: true) }.joined(separator: ",") }
        guard !rules.isEmpty else { return "" }
        var off = closedDays
        if holidaysOff, !groups.contains(where: { $0.days.contains(Self.holidays) }) { off.insert(Self.holidays) }
        if !off.isEmpty { rules.append(Self.days(off) + " off") }
        return (rules + dates).joined(separator: "; ")
    }

    private static func clock(_ minutes: Int, end: Bool = false) -> String {
        if end, minutes == 0 { return "24:00" }
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// "Mo-Fr", "Sa,Su", "Su,PH": three days in a row or more as a run.
    private static func days(_ days: Set<Int>) -> String {
        let names = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
        var parts: [String] = [], day = 0
        while day < 7 {
            guard days.contains(day) else { day += 1; continue }
            var last = day
            while last < 6, days.contains(last + 1) { last += 1 }
            if last - day >= 2 { parts.append(names[day] + "-" + names[last]) } else { parts += (day...last).map { names[$0] } }
            day = last + 1
        }
        if days.contains(holidays) { parts.append("PH") }
        return parts.joined(separator: ",")
    }
}
