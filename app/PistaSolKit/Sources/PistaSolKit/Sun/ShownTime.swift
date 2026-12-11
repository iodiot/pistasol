import Foundation

/// The moment the app shows: the clock's, until the person picks one of their own. Theirs stays while they look around
/// and glance at another app; coming back after a while is a new look at the courts, and shows now again.
public struct ShownTime: Sendable, Equatable {
    /// Away for this long, the app comes back to now.
    public static let awayMax: TimeInterval = 30 * 60

    public private(set) var date: Date
    /// It runs with the clock.
    public private(set) var isNow: Bool
    /// Set for a screenshot: it stays until the person picks another.
    private var fixed = false
    private var leftAt: Date?

    public init(now: Date) {
        date = now
        isNow = true
    }

    public init(fixed date: Date) {
        self.date = date
        isNow = false
        fixed = true
    }

    public mutating func pick(_ date: Date) {
        self.date = date
        isNow = false
        fixed = false
    }

    public mutating func showNow(_ now: Date) {
        date = now
        isNow = true
        fixed = false
    }

    /// The clock moved on.
    public mutating func tick(now: Date) { if isNow { date = now } }

    /// Another city: an hour the person picked stays that hour on its clocks.
    public mutating func move(from old: TimeZone, to new: TimeZone) {
        guard !isNow else { return }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = old
        let wall = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        cal.timeZone = new
        date = cal.date(from: wall) ?? date
    }

    public mutating func left(at now: Date) { leftAt = now }

    public mutating func cameBack(at now: Date) {
        if let leftAt, !fixed, now.timeIntervalSince(leftAt) >= Self.awayMax { showNow(now) }
        leftAt = nil
        tick(now: now)
    }
}
