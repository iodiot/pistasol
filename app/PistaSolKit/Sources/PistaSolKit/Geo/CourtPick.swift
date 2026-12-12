/// Which court a tap means.
public enum CourtPick {
    /// The court under the finger, or else the one whose edge is nearest, within `reach`. Everything is in points on
    /// the screen; the index is into `courts`, the outlines as they are drawn.
    public static func hit(at p: LocalPoint, in courts: [[LocalPoint]], reach: Double) -> Int? {
        if let under = courts.firstIndex(where: { contains($0, p) }) { return under }
        var best: (index: Int, distance: Double)?
        for (i, court) in courts.enumerated() {
            for (a, b) in zip(court, court.dropFirst() + court.prefix(1)) {
                let d = distance(p, a, b)
                if d <= reach, d < best?.distance ?? .infinity { best = (i, d) }
            }
        }
        return best?.index
    }

    /// From a point to a line between two others.
    private static func distance(_ p: LocalPoint, _ a: LocalPoint, _ b: LocalPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let long = dx * dx + dy * dy
        let t = long == 0 ? 0 : min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / long, 0), 1)
        let x = a.x + t * dx - p.x, y = a.y + t * dy - p.y
        return (x * x + y * y).squareRoot()
    }
}
