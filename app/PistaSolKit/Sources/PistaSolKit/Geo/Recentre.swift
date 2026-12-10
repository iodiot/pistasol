import Foundation

/// A position fix and when it was taken.
public struct Fix: Sendable, Equatable {
    public var point: GeoPoint
    public var time: Date
    public init(point: GeoPoint, time: Date) { self.point = point; self.time = time }
}

/// What the "show my location" button does with the fixes it gets.
///
/// A press shows a recent fix at once and asks for a fresh one; the fresh fix moves the map again when it
/// lands far from what was shown. An older fix is not shown: the person may have moved since, and the map
/// would land where they were rather than where they are.
public struct Recentre: Sendable {
    /// A fix up to this old is shown at once on a press.
    public static let recentFixS: TimeInterval = 60
    /// A fresh fix this far from the one shown moves the map again.
    public static let moveAgainM: Double = 30

    public enum Failure: Sendable, Equatable { case show(GeoPoint), notice, nothing }

    private var waiting = false
    private var shown: GeoPoint?
    private var fallback: GeoPoint?

    public init() {}

    /// The point to show now, if any. A fresh fix is asked for unless `tracking` already shows it.
    ///
    /// `tracking`: location updates are running, and they report only movement, so the last fix is where the
    /// phone is however old it is: it shows at once and nothing waits for another.
    public mutating func pressed(lastFix: Fix?, at now: Date, tracking: Bool = false) -> GeoPoint? {
        if tracking, let lastFix {
            waiting = false
            shown = nil
            fallback = nil
            return lastFix.point
        }
        waiting = true
        fallback = lastFix?.point
        if let lastFix, now.timeIntervalSince(lastFix.time) <= Self.recentFixS {
            shown = lastFix.point
        } else {
            shown = nil
        }
        return shown
    }

    /// The point to show for a new fix, if the press is still waiting for one and it changes the picture.
    public mutating func fixArrived(_ point: GeoPoint) -> GeoPoint? {
        guard waiting else { return nil }
        waiting = false
        defer { shown = nil; fallback = nil }
        if let shown, distanceM(shown, point) < Self.moveAgainM { return nil }
        return point
    }

    /// No fresh fix: fall back to an older one, or tell the person when there is nothing to show.
    public mutating func failed() -> Failure {
        guard waiting else { return .nothing }
        waiting = false
        defer { shown = nil; fallback = nil }
        if shown != nil { return .nothing }
        if let fallback { return .show(fallback) }
        return .notice
    }
}
