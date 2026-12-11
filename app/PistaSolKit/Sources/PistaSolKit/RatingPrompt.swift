import Foundation

/// When to ask for a rating: rarely, and only someone who keeps coming back.
///
/// The app asks with the system's own sheet, which shows itself at most three times a year; this keeps well under that.
public struct RatingPrompt: Codable, Equatable, Sendable {
    /// Used on this many different days…
    static let daysUsedMin = 4
    /// …over at least a week.
    static let weekDays = 7.0
    static let daysBetween = 120.0
    static let daysAfterStore = 365.0

    private var firstUse: Date?
    private var lastDay: Date?
    private var daysUsed = 0
    private var quietUntil: Date?

    public init() {}

    /// The app was used: counted once a day.
    public mutating func used(on date: Date, calendar: Calendar = .current) {
        if firstUse == nil { firstUse = date }
        let today = calendar.startOfDay(for: date)
        guard today != lastDay else { return }
        lastDay = today
        daysUsed += 1
    }

    public func isDue(at date: Date) -> Bool {
        guard let firstUse, daysUsed >= Self.daysUsedMin, date.timeIntervalSince(firstUse) >= Self.weekDays * 86_400 else { return false }
        return quietUntil.map { date >= $0 } ?? true
    }

    /// The sheet was asked for.
    public mutating func asked(at date: Date) { keepQuiet(until: date.addingTimeInterval(Self.daysBetween * 86_400)) }

    /// The person went to the App Store from Settings themselves.
    public mutating func openedStore(at date: Date) { keepQuiet(until: date.addingTimeInterval(Self.daysAfterStore * 86_400)) }

    private mutating func keepQuiet(until date: Date) { quietUntil = max(quietUntil ?? date, date) }
}
