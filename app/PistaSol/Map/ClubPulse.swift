import MapLibre
import UIKit

/// The ring that grows out of every club dot and fades, every 1.8 s. Core Animation draws it over the map: as a layer
/// of the map, each step of it redrew the whole map, on every frame of the display, all the time, and a menu sliding up
/// or a finger moving the map had to share those frames.
@MainActor
final class ClubPulse {
    struct Club {
        let id: String
        let at: CLLocationCoordinate2D
        let colour: UIColor
    }

    private static let period: CFTimeInterval = 1.8
    /// Just outside the dot and its edge, which it would paint over.
    private static let smallest: CGFloat = 11
    private static let largest: CGFloat = 28

    private let view = UIView()
    private weak var map: MLNMapView?
    private var clubs: [Club] = []
    private var rings: [String: CAShapeLayer] = [:]
    /// All rings grow together, from this moment on.
    private let start = CACurrentMediaTime()
    private var cameBack: NSObjectProtocol?

    /// Hidden while something is open over the map or the slider is held.
    var paused = false {
        didSet { if paused != oldValue { view.isHidden = paused; if !paused { place() } } }
    }

    init() {
        view.isUserInteractionEnabled = false
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // the system drops a layer's animations in the background
        cameBack = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
    }

    func attach(to map: MLNMapView) {
        self.map = map
        view.frame = map.bounds
        map.insertOverCanvas(view)
    }

    func show(_ clubs: [Club]) {
        self.clubs = clubs
        place()
    }

    /// Puts the rings over their dots: after every step of a move of the map, and when the clubs change.
    func place() {
        guard let map, !paused else { return }
        map.keepUnderLabels(view)
        let gone = MapCoordinator.clubMarkerGoneZoom, full = MapCoordinator.clubMarkerFullZoom
        let fade = min(max((gone - map.zoomLevel) / (gone - full), 0), 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer.opacity = Float(fade)
        var shown = Set<String>()
        if fade > 0 {
            let area = view.bounds.insetBy(dx: -Self.largest, dy: -Self.largest)
            for club in clubs {
                let p = map.convert(club.at, toPointTo: view)
                guard area.contains(p) else { continue }
                shown.insert(club.id)
                let ring = rings[club.id] ?? makeRing(club.id)
                ring.position = p
                ring.fillColor = club.colour.withAlphaComponent(0.22).cgColor
                ring.strokeColor = club.colour.withAlphaComponent(0.9).cgColor
                if ring.animation(forKey: "pulse") == nil { animate(ring) }
            }
        }
        for (id, ring) in rings where !shown.contains(id) {
            ring.removeFromSuperlayer()
            rings[id] = nil
        }
        CATransaction.commit()
    }

    private func makeRing(_ id: String) -> CAShapeLayer {
        let ring = CAShapeLayer()
        ring.bounds = CGRect(x: 0, y: 0, width: Self.largest * 2, height: Self.largest * 2)
        ring.path = UIBezierPath(ovalIn: ring.bounds).cgPath
        ring.lineWidth = 2.5
        ring.opacity = 0
        view.layer.addSublayer(ring)
        rings[id] = ring
        return ring
    }

    private func animate(_ ring: CAShapeLayer) {
        let inset = Self.largest - Self.smallest
        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = UIBezierPath(ovalIn: ring.bounds.insetBy(dx: inset, dy: inset)).cgPath
        grow.toValue = ring.path
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.46, 0.45, 0.94)   // fast, then slowing
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let pulse = CAAnimationGroup()
        pulse.animations = [grow, fade]
        pulse.duration = Self.period
        pulse.repeatCount = .infinity
        pulse.beginTime = start
        ring.add(pulse, forKey: "pulse")
    }
}
