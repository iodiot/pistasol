import Foundation

/// The words a reader of opening hours needs, in the app's language.
public struct OpeningHoursWords: Sendable {
    /// Short day names, Monday first.
    public var days: [String]
    /// Short month names, January first.
    public var months: [String]
    public var holidays: String
    public var closed: String
    public var allDay: String

    public init(days: [String], months: [String], holidays: String, closed: String, allDay: String) {
        self.days = days; self.months = months; self.holidays = holidays; self.closed = closed; self.allDay = allDay
    }
}

private let osmDays = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
private let osmMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

private func readDays(_ spec: String, words: OpeningHoursWords) -> String? {
    var parts: [String] = []
    for token in spec.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
        if token == "PH" { parts.append(words.holidays); continue }
        let ends = token.split(separator: "-").map(String.init)
        if ends.allSatisfy({ osmDays.contains($0) }) {
            let names = ends.map { words.days[osmDays.firstIndex(of: $0)!] }
            parts.append(names.joined(separator: "–"))
            continue
        }
        // a date: "Dec 25" becomes "25 Dec"
        let date = token.split(separator: " ").map(String.init)
        if date.count == 2, let m = osmMonths.firstIndex(of: date[0]), let day = Int(date[1]) {
            parts.append("\(day) \(words.months[m])")
            continue
        }
        return nil
    }
    return parts.joined(separator: ", ")
}

private func readTimes(_ spec: String, words: OpeningHoursWords) -> String? {
    let s = spec.trimmingCharacters(in: .whitespaces).lowercased()
    if s == "off" || s == "closed" { return words.closed }
    var ranges: [String] = []
    for range in s.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
        let ends = range.split(separator: "-").map(String.init)
        guard ends.count == 2, ends.allSatisfy({ $0.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil })
        else { return nil }
        ranges.append(ends.joined(separator: "–"))
    }
    return ranges.isEmpty ? nil : ranges.joined(separator: ", ")
}

// MARK: - Rules

/// One rule of an `opening_hours` value: the days it covers and its hours that day.
struct OpeningHoursRule {
    var daysSpec: String?               // nil: every day
    var timesSpec: String
    var weekdays: Set<Int>              // Monday = 0; empty for a rule on dates or holidays only
    var dates: [(month: Int, day: Int)] // a rule on dates ("Dec 25") wins over the weekday rules that day
    var minutes: [(Int, Int)]           // opening ranges in minutes from midnight, past 24:00 into the night; empty when closed

    func applies(on day: Date, calendar: Calendar) -> Bool {
        if !dates.isEmpty {
            let c = calendar.dateComponents([.month, .day], from: day)
            return dates.contains { $0.month == c.month && $0.day == c.day }
        }
        if daysSpec == nil { return true }
        return weekdays.contains((calendar.component(.weekday, from: day) + 5) % 7)
    }
}

/// The rules of an `opening_hours` value, or nil when a part cannot be read. "24/7" is one rule for every day.
/// Public holidays (PH) are kept in the text but cannot be told apart from other days, so they change no weekday.
/// Rules on dates come after the weekday rules, so they win on their dates.
func openingHoursRules(_ text: String) -> [OpeningHoursRule]? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    if trimmed == "24/7" {
        return [OpeningHoursRule(daysSpec: nil, timesSpec: "24/7", weekdays: Set(0..<7), dates: [], minutes: [(0, 24 * 60)])]
    }
    var weekdayRules: [OpeningHoursRule] = [], dateRules: [OpeningHoursRule] = []
    for rule in trimmed.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) where !rule.isEmpty {
        var daysSpec: String?
        var times = rule
        if let space = rule.firstIndex(of: " "), rule.first?.isLetter == true {
            let head = String(rule[..<space])
            let rest = rule[rule.index(after: space)...]
            // dates such as "Jan 01,Dec 25" hold a space of their own: take up to the times or "off"
            if osmMonths.contains(head), let cut = rest.range(of: #"\s(off|closed|\d{1,2}:\d{2})"#, options: .regularExpression) {
                daysSpec = head + " " + rest[..<cut.lowerBound]
                times = String(rest[rest.index(after: cut.lowerBound)...])
            } else {
                daysSpec = head
                times = String(rest)
            }
        } else if rule.first?.isLetter == true, !["off", "closed"].contains(rule.lowercased()) {
            return nil
        }
        var weekdays = Set<Int>(), dates: [(Int, Int)] = []
        if let daysSpec {
            for token in daysSpec.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                if token == "PH" { continue }
                let ends = token.split(separator: "-").map(String.init)
                if !ends.isEmpty, ends.count <= 2, ends.allSatisfy({ osmDays.contains($0) }) {
                    let a = osmDays.firstIndex(of: ends[0])!, b = osmDays.firstIndex(of: ends.last!)!
                    var d = a
                    while true { weekdays.insert(d); if d == b { break }; d = (d + 1) % 7 }
                    continue
                }
                let date = token.split(separator: " ").map(String.init)
                if date.count == 2, let m = osmMonths.firstIndex(of: date[0]), let day = Int(date[1]) {
                    dates.append((m + 1, day))
                    continue
                }
                return nil
            }
        }
        var minutes: [(Int, Int)] = []
        let spec = times.trimmingCharacters(in: .whitespaces).lowercased()
        if spec != "off" && spec != "closed" {
            for range in spec.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                let ends = range.split(separator: "-").map { $0.split(separator: ":").compactMap { Int($0) } }
                guard ends.count == 2, ends.allSatisfy({ $0.count == 2 && (0...24).contains($0[0]) && (0..<60).contains($0[1]) })
                else { return nil }
                let a = ends[0][0] * 60 + ends[0][1], b = ends[1][0] * 60 + ends[1][1]
                minutes.append((a, b <= a ? b + 24 * 60 : b))
            }
        }
        let rule = OpeningHoursRule(daysSpec: daysSpec, timesSpec: times, weekdays: weekdays, dates: dates, minutes: minutes)
        if dates.isEmpty { weekdayRules.append(rule) } else { dateRules.append(rule) }
    }
    let all = weekdayRules + dateRules
    return all.isEmpty ? nil : all
}

// MARK: - Rows for the card, and whether the club is open

/// One line of the opening hours as the card shows it.
public struct OpeningHoursRow: Sendable, Equatable {
    /// "Mon–Fri", "Sat, Sun, holidays"; nil for hours that hold every day.
    public var days: String?
    /// "08:00–22:30", "08:30–14:30, 16:30–21:30", or the word for closed.
    public var times: String
    /// The rule that sets the hours of `day`.
    public var isToday: Bool
}

/// The opening hours as rows in the order they were written, the one that sets the hours of `day` marked.
/// Nil when a part cannot be read: the card then shows the text as it is.
public func openingHoursRows(_ text: String, words: OpeningHoursWords, on day: Date, timeZone: TimeZone) -> [OpeningHoursRow]? {
    guard let rules = openingHoursRules(text) else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let today = rules.lastIndex { $0.applies(on: day, calendar: cal) }
    // back in the order they were written (date rules were moved last to win)
    let written = text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    var rows: [OpeningHoursRow] = []
    for (i, rule) in rules.enumerated() {
        if rule.timesSpec == "24/7" { rows.append(OpeningHoursRow(days: nil, times: words.allDay, isToday: true)); continue }
        guard let times = readTimes(rule.timesSpec, words: words) else { return nil }
        var days: String?
        if let spec = rule.daysSpec {
            guard let read = readDays(spec, words: words) else { return nil }
            days = read
        }
        rows.append(OpeningHoursRow(days: days, times: times, isToday: i == today))
    }
    let order = rules.map { r in written.firstIndex { $0.hasPrefix(r.daysSpec ?? r.timesSpec) } ?? 0 }
    return zip(order, rows).sorted { $0.0 < $1.0 }.map(\.1)
}

/// Whether the club is open at a moment.
public enum OpenStatus: Sendable, Equatable {
    case open(until: Date)
    /// Closed now; opens again later that day, or not again that day (nil).
    case closed(opensAt: Date?)
    case closedAllDay
}

public func openStatus(_ openingHours: String?, at moment: Date, timeZone: TimeZone) -> OpenStatus? {
    guard let intervals = openIntervals(openingHours, on: moment, timeZone: timeZone) else { return nil }
    // the night of the day before: open until one in the morning
    let midnight = localDayRange(containing: moment, timeZone: timeZone).start
    if let night = openIntervals(openingHours, on: midnight.addingTimeInterval(-3600), timeZone: timeZone)?
        .first(where: { $0.end > moment && $0.start < midnight }) {
        return .open(until: night.end)
    }
    if intervals.isEmpty { return .closedAllDay }
    if let now = intervals.first(where: { moment >= $0.start && moment < $0.end }) {
        // two ranges that meet ("08:00-14:00,14:00-22:00") read as one
        var end = now.end
        while let next = intervals.first(where: { $0.start == end }) { end = next.end }
        return .open(until: end)
    }
    return .closed(opensAt: intervals.map(\.start).filter { $0 > moment }.min())
}
