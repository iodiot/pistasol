import MapLibre
import UIKit

/// Where you are: a blue dot with a soft beam toward where the phone faces, so that among courts all round you can
/// tell the one ahead from the one behind. The beam narrows as the compass grows sure and hides when there is none.
final class UserDot: MLNUserLocationAnnotationView {
    private static let beamReach: CGFloat = 60
    private static let blue = UIColor(red: 0.04, green: 0.48, blue: 1, alpha: 1)

    private let halo = CAShapeLayer()
    private let beam = CALayer()
    private let beamFill = CAGradientLayer()
    private let beamShape = CAShapeLayer()
    private let dot = CALayer()
    private var shownWidth: CGFloat = -1

    override init(reuseIdentifier: String?) {
        super.init(reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        isUserInteractionEnabled = false
        let mid = CGPoint(x: 12, y: 12)

        halo.fillColor = Self.blue.withAlphaComponent(0.1).cgColor
        halo.strokeColor = Self.blue.withAlphaComponent(0.25).cgColor
        halo.lineWidth = 1
        halo.position = mid
        layer.addSublayer(halo)

        let side = Self.beamReach * 2
        beam.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        beam.position = mid
        beamFill.type = .radial
        beamFill.frame = beam.bounds
        beamFill.startPoint = CGPoint(x: 0.5, y: 0.5)
        beamFill.endPoint = CGPoint(x: 1, y: 1)
        beamFill.colors = [Self.blue.withAlphaComponent(0.65).cgColor, Self.blue.withAlphaComponent(0).cgColor]
        beamFill.mask = beamShape
        beam.addSublayer(beamFill)
        beam.isHidden = true
        layer.addSublayer(beam)

        dot.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        dot.position = mid
        dot.cornerRadius = 11
        dot.backgroundColor = Self.blue.cgColor
        dot.borderColor = UIColor.white.cgColor
        dot.borderWidth = 3.5
        dot.shadowColor = UIColor.black.cgColor
        dot.shadowOpacity = 0.25
        dot.shadowRadius = 3
        dot.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(dot)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Not to be touched: the map would take the whole square round the beam for the dot, and no tap on the courts
    /// beside you would reach them.
    override var hitTestLayer: CALayer? { nil }

    override func update() {
        guard let map = mapView, let location = userLocation?.location else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // the circle of uncertainty, drawn only when it reaches past the dot
        let metres = max(location.horizontalAccuracy, 0)
        let radius = CGFloat(metres / map.metersPerPoint(atLatitude: location.coordinate.latitude))
        if radius > 14 {
            halo.path = UIBezierPath(ovalIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)).cgPath
            halo.isHidden = false
        } else {
            halo.isHidden = true
        }

        var compass: (toward: Double, accuracy: Double)?
        if let heading = userLocation?.heading, heading.headingAccuracy >= 0 {
            compass = (heading.trueHeading >= 0 ? heading.trueHeading : heading.magneticHeading, heading.headingAccuracy)
        }
        #if targetEnvironment(simulator)
        // the simulator has no compass (launch argument -PSFakeHeading degrees)
        if let fake = UserDefaults.standard.string(forKey: "PSFakeHeading").flatMap(Double.init) { compass = (fake, 20) }
        #endif

        if let (toward, accuracy) = compass {
            // a sure compass gives a narrow beam, an unsure one a wide one
            let width = CGFloat(min(max(accuracy * 2, 40), 100))
            if abs(width - shownWidth) > 2 { shapeBeam(width: width) }
            let angle = CGFloat((toward - map.direction) * .pi / 180)
            beam.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            beam.isHidden = false
        } else {
            beam.isHidden = true
        }
        CATransaction.commit()
    }

    /// A wedge pointing up from the centre, `width` degrees across.
    private func shapeBeam(width: CGFloat) {
        shownWidth = width
        let c = CGPoint(x: Self.beamReach, y: Self.beamReach)
        let half = width / 2 * .pi / 180
        let up = -CGFloat.pi / 2
        let path = UIBezierPath()
        path.move(to: c)
        path.addArc(withCenter: c, radius: Self.beamReach, startAngle: up - half, endAngle: up + half, clockwise: true)
        path.close()
        beamShape.path = path.cgPath
    }
}
