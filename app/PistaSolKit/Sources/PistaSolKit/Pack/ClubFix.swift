import Foundation

/// What a person says is wrong about a club and any of its courts, filled in on one page and sent in one go: a letter
/// for each court that was changed. What is said of the club goes once, with the court the page was opened from.
public struct ClubFix: Sendable, Equatable {
    /// All the club's courts, in the order of their numbers.
    public private(set) var courts: [CourtFix]
    private let opened: Int
    private var picked: Int

    public init(opened court: Court, among all: [Court], club: Club?, onSite: Set<String>) {
        let others = court.clubID == nil ? [] : all.filter { $0.clubID == court.clubID && $0.id != court.id }
        let sorted = ([court] + others).sorted { a, b in
            let order = (a.number ?? "").localizedStandardCompare(b.number ?? "")
            // one without a number comes last
            if (a.number == nil) != (b.number == nil) { return b.number == nil }
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
        courts = sorted.map { CourtFix(court: $0, club: club, onSite: onSite) }
        opened = sorted.firstIndex { $0.id == court.id } ?? 0
        picked = opened
    }

    /// The court being looked at.
    public var court: CourtFix {
        get { courts[picked] }
        set { courts[picked] = newValue }
    }

    /// What is said of the club, and the comment: only those fields of it are to be used.
    public var club: CourtFix {
        get { courts[opened] }
        set { courts[opened] = newValue }
    }

    public mutating func pick(_ courtID: String) {
        if let i = courts.firstIndex(where: { $0.courtID == courtID }) { picked = i }
    }

    /// What there is to send.
    public var letters: [CourtFix] { courts.filter(\.isWorthSending) }
    public var isWorthSending: Bool { courts.contains(where: \.isWorthSending) }
}
