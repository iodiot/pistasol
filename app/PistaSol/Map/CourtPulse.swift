import MapLibre
import MetalKit
import PistaSolKit
import UIKit

/// Waves in the court's own shape that run out from the court picked: it keeps the look of the others, and they tell
/// which one it is. Core Animation draws them over the map, which does not redraw for them.
@MainActor
final class CourtPulse {
    private static let period: CFTimeInterval = 2
    /// How far out a wave goes, in points.
    private static let reach: CGFloat = 10

    private let view = UIView()
    private weak var map: MLNMapView?
    private var court: [CLLocationCoordinate2D] = []
    /// One starts when the other is halfway, so that there is always one to see.
    private let waves = [CAShapeLayer(), CAShapeLayer()]
    private let start = CACurrentMediaTime()
    /// The outline on the screen round its middle, as the waves have it now.
    private var outline: [CGPoint] = []
    private var cameBack: NSObjectProtocol?

    init() {
        view.isUserInteractionEnabled = false
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        for wave in waves {
            wave.fillColor = nil
            wave.strokeColor = StyleE.ink.cgColor
            wave.lineWidth = 2.5
            wave.lineJoin = .round
            wave.opacity = 0
            view.layer.addSublayer(wave)
        }
        // the system drops a layer's animations in the background
        cameBack = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.outline = []; self?.place() }
        }
    }

    func attach(to map: MLNMapView) {
        self.map = map
        view.frame = map.bounds
        map.insertOverCanvas(view)
    }

    /// The court picked, by its outline; nil for none.
    func show(_ ring: [GeoPoint]?) {
        var corners = (ring ?? []).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        if corners.count > 1, let a = corners.first, let b = corners.last, a.latitude == b.latitude, a.longitude == b.longitude { corners.removeLast() }
        guard corners.count != court.count || zip(corners, court).contains(where: { $0.latitude != $1.latitude || $0.longitude != $1.longitude }) else { return }
        court = corners
        outline = []
        place()
    }

    /// Puts the waves round the court: after every step of a move of the map, too.
    func place() {
        guard let map else { return }
        view.isHidden = court.count < 3
        guard court.count >= 3 else { return }
        map.keepUnderLabels(view)
        let points = court.map { map.convert($0, toPointTo: view) }
        let n = CGFloat(points.count)
        let middle = CGPoint(x: points.reduce(0) { $0 + $1.x } / n, y: points.reduce(0) { $0 + $1.y } / n)
        let shape = points.map { CGPoint(x: $0.x - middle.x, y: $0.y - middle.y) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        waves.forEach { $0.position = middle }
        // moved and not zoomed or turned, they run on as they are
        if outline.count != shape.count || zip(outline, shape).contains(where: { abs($0.x - $1.x) > 0.2 || abs($0.y - $1.y) > 0.2 }) {
            outline = shape
            for (i, wave) in waves.enumerated() { run(wave, delay: Double(i) / Double(waves.count)) }
        }
        CATransaction.commit()
    }

    private func run(_ wave: CAShapeLayer, delay: Double) {
        let near = Self.path(outline, out: 2), far = Self.path(outline, out: Self.reach)
        if UIAccessibility.isReduceMotionEnabled {
            wave.removeAnimation(forKey: "wave")
            wave.path = near
            wave.opacity = delay == 0 ? 1 : 0
            return
        }
        wave.path = far
        wave.opacity = 0
        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = near
        grow.toValue = far
        grow.timingFunction = CAMediaTimingFunction(name: .linear)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.95
        fade.toValue = 0
        let both = CAAnimationGroup()
        both.animations = [grow, fade]
        both.duration = Self.period
        both.repeatCount = .infinity
        both.beginTime = start - Self.period * (1 - delay)   // from the same moment each time: a zoom does not start it over
        wave.add(both, forKey: "wave")
    }

    /// The outline with each side moved out by as many points.
    private static func path(_ outline: [CGPoint], out: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let n = outline.count
        for i in 0..<n {
            let p = outline[i], a = outline[(i + n - 1) % n], b = outline[(i + 1) % n]
            func unit(_ from: CGPoint, _ to: CGPoint) -> CGPoint {
                let d = max(hypot(to.x - from.x, to.y - from.y), 0.001)
                return CGPoint(x: (to.x - from.x) / d, y: (to.y - from.y) / d)
            }
            // on past the corner along both its sides: for a right angle that moves both sides out by `out`
            let u = unit(a, p), v = unit(b, p)
            let q = CGPoint(x: p.x + (u.x + v.x) * out, y: p.y + (u.y + v.y) * out)
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        path.closeSubpath()
        return path
    }
}

extension MLNMapView {
    private var canvas: UIView? { subviews.first { $0 is MTKView } }

    /// Puts a view right over the drawn map.
    func insertOverCanvas(_ view: UIView) {
        if let canvas { canvas.insertSubview(view, at: 0) } else { addSubview(view) }
    }

    /// Keeps such a view under the names and the numbers: the map puts them in a view of its own, which comes later
    /// and goes under all that is there.
    func keepUnderLabels(_ view: UIView) {
        guard let canvas, let labels = canvas.subviews.first(where: { String(describing: type(of: $0)).contains("AnnotationContainer") }),
              let mine = canvas.subviews.firstIndex(of: view), let theirs = canvas.subviews.firstIndex(of: labels), mine > theirs else { return }
        canvas.insertSubview(view, belowSubview: labels)
    }

    /// Keeps such a view right over the names and the numbers, under the dot for where you are.
    func keepOverLabels(_ view: UIView) {
        guard let canvas, let labels = canvas.subviews.first(where: { String(describing: type(of: $0)).contains("AnnotationContainer") }),
              let mine = canvas.subviews.firstIndex(of: view), let theirs = canvas.subviews.firstIndex(of: labels), mine < theirs else { return }
        canvas.insertSubview(view, aboveSubview: labels)
    }
}
