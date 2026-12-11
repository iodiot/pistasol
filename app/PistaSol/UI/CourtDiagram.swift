import PistaSolKit
import SwiftUI

/// Top view of the court (A left, B right) with the shadows that fall on it right now.
struct CourtDiagramView: View {
    let diagram: CourtDiagram?
    let exposure: Exposure?
    var windRelativeDeg: Double? = nil
    var windKmh: Double? = nil
    /// Wind too light for an arrow (under `calmWindKmh`): the diagram says so instead of showing nothing.
    var calmKmh: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A single court is narrower: 6 m to 10.
    private var isSingle: Bool { diagram.map { $0.widthM < 8 } ?? false }

    /// The court's rectangle inside a diagram of this size.
    private static func courtRect(_ size: CGSize, single: Bool) -> CGRect {
        let court = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.09, dy: size.height * 0.13)
        return single ? court.insetBy(dx: 0, dy: court.height * 0.2) : court
    }

    /// The wind arrow across the court centre, in the direction the wind blows, kept inside the court at any angle
    /// (the margin leaves room for the arrowhead and its halo). `d` is the unit direction.
    private static func windArrow(_ size: CGSize, deg: Double, single: Bool) -> (tail: CGPoint, tip: CGPoint, d: CGPoint, len: CGFloat) {
        let court = courtRect(size, single: single)
        let a = deg * .pi / 180
        let d = CGPoint(x: cos(a), y: sin(a))
        let margin: CGFloat = 12
        var len = min(court.width, court.height * 2) * 0.28
        if abs(d.x) > 0.001 { len = min(len, (court.width / 2 - margin) / abs(d.x)) }
        if abs(d.y) > 0.001 { len = min(len, (court.height / 2 - margin) / abs(d.y)) }
        return (CGPoint(x: court.midX - d.x * len, y: court.midY - d.y * len),
                CGPoint(x: court.midX + d.x * len, y: court.midY + d.y * len), d, len)
    }

    var body: some View {
        diagram(windRelativeDeg: windRelativeDeg)
            .overlay {
                // light streaks run along the arrow, tail to tip, faster in a stronger wind: the air moves
                // (a layer of its own, so the shadows under it are not redrawn every frame)
                if let w = windRelativeDeg, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                        Canvas { ctx, size in
                            let arrow = Self.windArrow(size, deg: w, single: isSingle)
                            let back = CGPoint(x: arrow.tip.x - arrow.d.x * 9, y: arrow.tip.y - arrow.d.y * 9)
                            var shaft = Path()
                            shaft.move(to: arrow.tail); shaft.addLine(to: back)
                            let speed = 14 + min(windKmh ?? 10, 60) * 1.5   // points a second
                            let period: Double = 18
                            let run = (timeline.date.timeIntervalSinceReferenceDate * speed).truncatingRemainder(dividingBy: period)
                            ctx.stroke(shaft, with: .color(.white.opacity(0.85)),
                                       style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [4, period - 4],
                                                          dashPhase: CGFloat(period - run)))
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }

    private func diagram(windRelativeDeg: Double?) -> some View {
        Canvas { ctx, size in
            // the court sits inside a margin; the sun travels on an ellipse in that margin, never outside the frame
            let sunR: CGFloat = max(6, size.height * 0.05)
            let court = Self.courtRect(size, single: isSingle)
            // the court's own metres to the drawing's points, and the lines at their places on a 20 m court
            let mx = court.width / (diagram?.lengthM ?? nominalCourtLengthM), my = court.height / (diagram?.widthM ?? nominalCourtWidthM)
            let sx = court.width / 20
            func pt(_ p: LocalPoint) -> CGPoint { CGPoint(x: court.midX + p.x * mx, y: court.midY + p.y * my) }
            func path(_ ring: [LocalPoint]) -> Path {
                var path = Path()
                path.addLines(ring.map(pt))
                path.closeSubpath()
                return path
            }
            let rounded = Path(roundedRect: court, cornerRadius: 3)
            let underRoof = exposure == .underRoof
            let unknown = diagram == nil && !underRoof
            ctx.fill(rounded, with: .color(underRoof ? Color(StyleE.courtRoof)
                                           : unknown ? Color(StyleE.courtNoSun) : Color(red: 0.25, green: 0.56, blue: 0.77)))
            if let diagram {
                var clipped = ctx
                clipped.clip(to: rounded)
                // shade is shade: the same smooth shapes the map draws on this court (buildings, trees and the
                // court's own walls merged, corners rounded), laid over the court at one opacity
                var shade = Path()
                for shape in diagram.shade {
                    shade.addPath(path(shape.outer))
                    for hole in shape.holes { shade.addPath(path(hole)) }
                }
                clipped.fill(shade, with: .color(Color(red: 0.12, green: 0.16, blue: 0.35).opacity(0.42)), style: FillStyle(eoFill: true))
            }
            ctx.stroke(rounded, with: .color(.white), lineWidth: 1.5)
            var lines = Path()
            lines.move(to: CGPoint(x: court.midX, y: court.minY - 3)); lines.addLine(to: CGPoint(x: court.midX, y: court.maxY + 3))
            for side in [-1.0, 1.0] {
                let x = court.midX + side * 6.95 * sx
                lines.move(to: CGPoint(x: x, y: court.minY)); lines.addLine(to: CGPoint(x: x, y: court.maxY))
            }
            lines.move(to: CGPoint(x: court.midX - 6.95 * sx, y: court.midY)); lines.addLine(to: CGPoint(x: court.midX + 6.95 * sx, y: court.midY))
            ctx.stroke(lines, with: .color(.white.opacity(0.9)), lineWidth: 1)
            if unknown {
                // no mark while a city's shade is still being worked out
                if exposure != nil { ctx.draw(Text("?").font(StyleE.serif(28, bold: true)).foregroundStyle(.white), at: CGPoint(x: court.midX, y: court.midY)) }
                return
            }
            let letter = max(11, size.height * 0.11)
            // each letter in the middle of its back zone, between the back wall and the service line (6.95 m from the net)
            let backZone = (10 - 6.95) / 2 * sx
            ctx.draw(Text("A").font(StyleE.serif(letter, bold: true)).foregroundStyle(.white), at: CGPoint(x: court.minX + backZone, y: court.midY))
            ctx.draw(Text("B").font(StyleE.serif(letter, bold: true)).foregroundStyle(.white), at: CGPoint(x: court.maxX - backZone, y: court.midY))
            if let w = windRelativeDeg {
                let (tail, tip, d, len) = Self.windArrow(size, deg: w, single: isSingle)
                var arrow = Path()
                arrow.move(to: tail); arrow.addLine(to: tip)
                let back = CGPoint(x: tip.x - d.x * 9, y: tip.y - d.y * 9)
                arrow.move(to: tip); arrow.addLine(to: CGPoint(x: back.x - d.y * 6, y: back.y + d.x * 6))
                arrow.move(to: tip); arrow.addLine(to: CGPoint(x: back.x + d.y * 6, y: back.y - d.x * 6))
                ctx.stroke(arrow, with: .color(Color(StyleE.halo)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                let windColour = Color(windKmh.map { StyleE.wind(kmh: $0) } ?? StyleE.wind)
                ctx.stroke(arrow, with: .color(windColour), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                if let kmh = windKmh {
                    // speed in a small pill just behind the tail of the arrow
                    let label = ctx.resolve(Text("\(Int(kmh.rounded())) km/h").font(StyleE.serif(11, bold: true))
                        .foregroundStyle(windColour))
                    let ts = label.measure(in: size)
                    // beside the middle of the arrow, on the side away from the net line where possible
                    var n = CGPoint(x: -d.y, y: d.x)
                    if n.y < 0 || (abs(n.y) < 0.2 && n.x < 0) { n = CGPoint(x: -n.x, y: -n.y) }
                    let off = abs(n.x) * (ts.width / 2) + abs(n.y) * (ts.height / 2) + 8
                    let mid = CGPoint(x: court.midX + d.x * len * 0.25, y: court.midY + d.y * len * 0.25)
                    var at = CGPoint(x: mid.x + n.x * off, y: mid.y + n.y * off)
                    // the pill stays on the court too
                    let half = CGSize(width: ts.width / 2 + 8, height: ts.height / 2 + 5)
                    at.x = min(max(at.x, court.minX + half.width), court.maxX - half.width)
                    at.y = min(max(at.y, court.minY + half.height), court.maxY - half.height)
                    let pill = CGRect(x: at.x - ts.width / 2 - 5, y: at.y - ts.height / 2 - 2, width: ts.width + 10, height: ts.height + 4)
                    ctx.fill(Path(roundedRect: pill, cornerRadius: pill.height / 2), with: .color(Color(StyleE.halo)))
                    ctx.draw(label, at: at)
                }
            }
            if windRelativeDeg == nil, let kmh = calmKmh {
                // light wind: no arrow, just say so in a small pill below the centre line
                let label = ctx.resolve(Text("Calm · \(Int(kmh.rounded())) km/h").font(StyleE.serif(11, bold: true))
                    .foregroundStyle(Color(StyleE.wind)))
                let ts = label.measure(in: size)
                let at = CGPoint(x: court.midX, y: court.midY + court.height * 0.25)
                let pill = CGRect(x: at.x - ts.width / 2 - 6, y: at.y - ts.height / 2 - 2, width: ts.width + 12, height: ts.height + 4)
                ctx.fill(Path(roundedRect: pill, cornerRadius: pill.height / 2), with: .color(Color(StyleE.halo)))
                ctx.draw(label, at: at)
            }
            if let diagram, diagram.sunAltitudeDeg > 0 {
                // sun marker on an ellipse around the court, in the direction the light comes from
                let a = diagram.sunRelativeDeg * .pi / 180
                let r = CGSize(width: size.width / 2 - sunR - 2, height: size.height / 2 - sunR - 2)
                let c = CGPoint(x: size.width / 2 + cos(a) * r.width, y: size.height / 2 + sin(a) * r.height)
                var orbit = Path(ellipseIn: CGRect(x: size.width / 2 - r.width, y: size.height / 2 - r.height,
                                                   width: r.width * 2, height: r.height * 2))
                orbit = orbit.strokedPath(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ctx.fill(orbit, with: .color(Color(StyleE.ink).opacity(0.25)))
                let dot = Path(ellipseIn: CGRect(x: c.x - sunR, y: c.y - sunR, width: sunR * 2, height: sunR * 2))
                ctx.fill(dot, with: .color(Color(StyleE.courtSun)))
                ctx.stroke(dot, with: .color(Color(StyleE.ink)), lineWidth: 2)
            }
        }
        .accessibilityLabel("Court diagram")
    }
}
