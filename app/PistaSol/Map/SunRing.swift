import MapLibre
import PistaSolKit
import UIKit

/// The sun's day round the picked court: a ring with its way from sunrise to sunset, yellow while the court is in the
/// sun and blue while it is in the shade, as the time slider has it, and the sun on it where it is now, its light
/// falling on the court. At night the moon goes on from where the sun went down, the way the sun goes below the
/// horizon, so that the ring is right all round the clock; and behind thick cloud, rain or snow these stand in its place. It keeps its size while the map is zoomed, so that it is never lost on it.
///
/// Core Animation draws it over the map: the sun goes round and glows without the map being drawn again.
@MainActor
final class SunRing {
    private static let band: CGFloat = 8.5
    private static let casing: CGFloat = 15
    private static let sunRadius: CGFloat = 12

    private let view = UIView()
    /// For the sun and the moon, which go over the courts' numbers; the rest is under them.
    private let overView = UIView()
    private weak var map: MLNMapView?
    private var court: Court?
    private var timeZone = TimeZone.current
    private var date = Date.distantPast
    private var radius: CGFloat = 120

    /// Everything, in the middle of the court; turned with the map.
    private let dial = CALayer()
    private let face = CALayer()
    private let bands = CALayer()
    private let bandsMask = CAShapeLayer()
    private let north = CAShapeLayer()
    private let overDial = CALayer()
    /// What turns to where the sun stands, drawn straight up from the middle: its light, and over it the sun or the moon.
    private let hand = CALayer()
    private let overHand = CALayer()
    private let moon = CALayer()
    private let cloud = CALayer()
    private let cloudSign = CALayer()
    private var sky = Sky.open
    private let beam = CAGradientLayer()
    private let beamShape = CAShapeLayer()
    private let glow = CAGradientLayer()
    private let sun = CALayer()

    /// What the court gets through the day; empty until that is worked out.
    private var day: [SunRingBand] = []
    /// Where the hand stands, in degrees that may go past 360, so that it turns the short way.
    private var azimuth = 0.0
    private var isSunUp = false
    /// The map is drawn dark: the ring is dimmed.
    private var isDark = false
    /// The court was just picked: the sun comes round from sunrise as soon as the day is worked out and the court is
    /// in sight. The card often opens over it, and the map moves it out from under there first.
    private var isEntering = false
    private var entryDeadline = Date.distantPast
    /// The part of the map in sight.
    var stage = CGRect.zero {
        didSet { if stage != oldValue { enterIfReady() } }
    }
    private var cameBack: NSObjectProtocol?

    init() {
        for view in [view, overView] {
            view.isUserInteractionEnabled = false
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.isHidden = true
        }
        view.layer.addSublayer(dial)
        overView.layer.addSublayer(overDial)
        overDial.addSublayer(overHand)
        for layer in [face, bands, north, hand] as [CALayer] { dial.addSublayer(layer) }
        bands.mask = bandsMask
        bandsMask.fillColor = nil
        bandsMask.strokeColor = UIColor.black.cgColor
        bandsMask.lineWidth = Self.casing + 4
        north.fillColor = StyleE.ink.cgColor

        beam.colors = [StyleE.courtSun.withAlphaComponent(0.75).cgColor, StyleE.courtSun.withAlphaComponent(0.2).cgColor]
        beam.mask = beamShape
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.colors = [StyleE.courtSun.withAlphaComponent(0.95).cgColor, StyleE.courtSun.withAlphaComponent(0.45).cgColor,
                       StyleE.courtSun.withAlphaComponent(0).cgColor]
        glow.locations = [0, 0.4, 1]
        for layer in [beam, glow] { hand.addSublayer(layer) }
        for layer in [sun, moon, cloud] { overHand.addSublayer(layer) }
        moon.opacity = 0
        cloud.opacity = 0
        drawSun()
        drawCloud()
        drawMoon()
        cameBack = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.breathe() }   // the system drops a layer's animations in the background
        }
    }

    func attach(to map: MLNMapView) {
        self.map = map
        for view in [overView, view] {
            view.frame = map.bounds
            map.insertOverCanvas(view)
        }
    }

    // MARK: - What it shows

    /// The court picked and the moment shown; nil for none. `radius` is what there is room for.
    func show(_ court: Court?, at date: Date, sky: Sky, timeZone: TimeZone, radius: CGFloat) {
        guard let court else {
            self.court = nil
            view.isHidden = true
            overView.isHidden = true
            return
        }
        let isNew = court.id != self.court?.id, isResized = abs(radius - self.radius) > 3
        let isOtherDay = isNew || !isSameDay(date, self.date, timeZone)
        guard isNew || isResized || date != self.date || sky != self.sky else { return }
        if sky != self.sky {
            self.sky = sky
            if sky.hidesSun { drawSign() }
        }
        self.court = court
        self.timeZone = timeZone
        self.date = date
        if isNew || isResized { self.radius = radius }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if isNew {
            view.isHidden = false
            overView.isHidden = false
            day = []
            isEntering = true
            entryDeadline = Date().addingTimeInterval(2)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2.1))
                self?.enterIfReady()
            }
            bands.sublayers?.forEach { $0.removeFromSuperlayer() }
            bandsMask.removeAllAnimations()
            bandsMask.strokeEnd = 0
        }
        if isNew || isResized { drawFace() }
        if isNew || isResized || isOtherDay { drawDay() }
        place()
        CATransaction.commit()
        turnHand(isNew: isNew, isJump: isOtherDay)
        if isNew {
            fadeIn()
            breathe()
        }
    }

    func setDay(_ day: [SunRingBand], for courtID: String) {
        guard courtID == court?.id else { return }
        self.day = day
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawDay()
        CATransaction.commit()
        enterIfReady()
    }

    /// The sun's light comes through to the court, or something stands in its way.
    func setExposure(_ exposure: Exposure?) {
        let opacity: Float = switch exposure {
        case .sun, .partly, nil: 1
        default: 0.3
        }
        if beam.opacity != opacity { beam.opacity = opacity }   // by itself, softly
    }

    /// Puts it round its court: after every step of a move of the map.
    func place() {
        guard let map, let court else { return }
        map.keepUnderLabels(view)
        map.keepOverLabels(overView)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let middle = map.convert(CLLocationCoordinate2D(latitude: court.center.lat, longitude: court.center.lon), toPointTo: view)
        let turn = -map.direction * .pi / 180
        for dial in [dial, overDial] {
            dial.position = middle
            dial.setAffineTransform(CGAffineTransform(rotationAngle: turn))
        }
        for layer in [moon, cloud] { layer.setAffineTransform(CGAffineTransform(rotationAngle: -turn - azimuth * .pi / 180)) }
        CATransaction.commit()
        enterIfReady()
    }

    private func isSameDay(_ a: Date, _ b: Date, _ timeZone: TimeZone) -> Bool {
        localDayRange(containing: a, timeZone: timeZone).start == localDayRange(containing: b, timeZone: timeZone).start
    }

    // MARK: - Drawing

    /// A direction on the ring, as layers measure angles: from the right, clockwise.
    private static func angle(_ azimuth: Double) -> CGFloat { CGFloat(azimuth - 90) * .pi / 180 }

    private func arc(_ from: Double, _ to: Double) -> CGPath {
        UIBezierPath(arcCenter: .zero, radius: radius, startAngle: Self.angle(from), endAngle: Self.angle(to), clockwise: true).cgPath
    }

    private func drawFace() {
        face.sublayers?.forEach { $0.removeFromSuperlayer() }
        for (colour, width) in [(StyleE.sheet, Self.casing), (SunMark.trackColour, Self.band)] {
            let ring = CAShapeLayer()
            ring.path = arc(0, 360)
            ring.fillColor = nil
            ring.strokeColor = colour.cgColor
            ring.lineWidth = width
            if width == Self.casing {   // lifts it off the map
                ring.shadowColor = StyleE.sheetText.cgColor
                ring.shadowOpacity = 0.3
                ring.shadowRadius = 3
                ring.shadowOffset = .zero
            }
            face.addSublayer(ring)
        }
        let tip = UIBezierPath()
        tip.move(to: CGPoint(x: 0, y: -radius - 5))
        tip.addLine(to: CGPoint(x: 4, y: -radius + 4))
        tip.addLine(to: CGPoint(x: -4, y: -radius + 4))
        tip.close()
        north.path = tip.cgPath

        let wide: CGFloat = 22, narrow: CGFloat = 5
        beam.bounds = CGRect(x: 0, y: 0, width: wide * 2, height: radius)
        beam.anchorPoint = CGPoint(x: 0.5, y: 1)
        beam.position = .zero
        let light = UIBezierPath()
        light.move(to: CGPoint(x: wide - narrow, y: 0))
        light.addLine(to: CGPoint(x: wide + narrow, y: 0))
        light.addLine(to: CGPoint(x: wide * 2, y: radius))
        light.addLine(to: CGPoint(x: 0, y: radius))
        light.close()
        beamShape.path = light.cgPath
        let reach = Self.sunRadius * 2.9
        glow.bounds = CGRect(x: 0, y: 0, width: reach * 2, height: reach * 2)
        glow.position = CGPoint(x: 0, y: -radius)
        sun.position = CGPoint(x: 0, y: -radius)
        for layer in [moon, cloud] { layer.position = CGPoint(x: 0, y: -radius) }
    }

    private func drawSun() {
        let rays = CAShapeLayer()
        rays.path = SunMark.rays(Self.sunRadius)
        rays.strokeColor = SunMark.rayColour.cgColor
        rays.lineWidth = 2
        rays.lineCap = .round
        let disc = CAShapeLayer()
        disc.path = SunMark.disc(Self.sunRadius)
        disc.fillColor = StyleE.courtSun.cgColor
        disc.strokeColor = UIColor.white.cgColor
        disc.lineWidth = 2.5
        sun.addSublayer(rays)
        sun.addSublayer(disc)
    }

    private func drawCloud() {
        let disc = CAShapeLayer()
        disc.path = SunMark.disc(Self.sunRadius)
        disc.fillColor = SunMark.cloudColour.cgColor
        disc.strokeColor = UIColor.white.cgColor
        disc.lineWidth = 2.5
        cloudSign.contentsGravity = .center
        for layer in [disc, cloudSign] { cloud.addSublayer(layer) }
    }

    /// Rain, snow or plain cloud, on its disc.
    private func drawSign() {
        let image = UIImage(systemName: SunMark.symbol(sky), withConfiguration: UIImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        guard let image else { return }
        // drawn to a picture of its own: a layer does not colour a symbol
        let drawn = UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cloudSign.bounds = CGRect(origin: .zero, size: drawn.size)
        cloudSign.contentsScale = drawn.scale
        cloudSign.contents = drawn.cgImage
        CATransaction.commit()
    }

    private func drawMoon() {
        let halo = CAGradientLayer()
        halo.type = .radial
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        halo.colors = [StyleE.sheet.withAlphaComponent(0.7).cgColor, StyleE.sheet.withAlphaComponent(0).cgColor]
        let reach = Self.sunRadius * 2.2
        halo.bounds = CGRect(x: 0, y: 0, width: reach * 2, height: reach * 2)
        let disc = CAShapeLayer()
        disc.path = SunMark.disc(Self.sunRadius)
        disc.fillColor = StyleE.ink.cgColor
        disc.strokeColor = UIColor.white.cgColor
        disc.lineWidth = 2.5
        let crescent = CAShapeLayer()
        crescent.path = SunMark.crescent(Self.sunRadius)
        crescent.fillColor = StyleE.sheet.cgColor
        for layer in [halo, disc, crescent] as [CALayer] { moon.addSublayer(layer) }
    }

    private func drawDay() {
        bands.sublayers?.forEach { $0.removeFromSuperlayer() }
        for part in day {
            let layer = CAShapeLayer()
            layer.path = arc(part.from, part.to)
            layer.fillColor = nil
            layer.lineWidth = Self.band
            layer.strokeColor = SunMark.colour(part.light).cgColor
            bands.addSublayer(layer)
        }
        for layer in [face, bands] { layer.opacity = isDark ? 0.75 : 1 }
        if let first = day.first, let last = day.last { bandsMask.path = arc(first.from, last.to) }
    }

    // MARK: - Moving

    private func turnHand(isNew: Bool, isJump: Bool) {
        guard let court else { return }
        let now = sunPosition(at: date, lat: court.center.lat, lon: court.center.lon)
        let was = azimuth
        azimuth = was + (now.azimuthDeg - was).remainder(dividingBy: 360)
        let wasDark = isDark
        isSunUp = now.isUp
        isDark = now.altitudeDeg < -2
        if isDark != wasDark { drawDay() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for hand in [hand, overHand] { hand.setValue(azimuth * .pi / 180, forKeyPath: "transform.rotation.z") }
        for layer in [moon, cloud] { layer.setAffineTransform(CGAffineTransform(rotationAngle: ((map?.direction ?? 0) - azimuth) * .pi / 180)) }
        overHand.opacity = isEntering ? 0 : 1   // until it comes round it is not there yet
        if isEntering { hand.opacity = 0 }
        if isNew { changeGuard() }
        CATransaction.commit()
        if !isNew { changeGuard() }   // one fades into the other
        guard isJump, !isNew, !UIAccessibility.isReduceMotionEnabled else { return }
        roll(from: was, duration: 0.5)
    }

    /// The sun by day, or the cloud before it; the moon by night.
    private func changeGuard() {
        let sunny: Float = isSunUp && !sky.hidesSun ? 1 : 0, cloudy: Float = isSunUp && sky.hidesSun ? 1 : 0
        if !isEntering, hand.opacity != sunny { hand.opacity = sunny }
        if sun.opacity != sunny { sun.opacity = sunny }
        if cloud.opacity != cloudy { cloud.opacity = cloudy }
        if moon.opacity != 1 - sunny - cloudy { moon.opacity = 1 - sunny - cloudy }
    }

    private func roll(from: Double, duration: TimeInterval) {
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = from * .pi / 180
        turn.toValue = azimuth * .pi / 180
        turn.duration = duration
        turn.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.15, 1)
        turn.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        for hand in [hand, overHand] { hand.add(turn, forKey: "turn") }
    }

    private func fadeIn() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.25
        dial.add(fade, forKey: "in")
    }

    private func enterIfReady() {
        guard isEntering, !day.isEmpty else { return }
        // most of the ring is in sight, or it is not going to be
        let room = radius * 0.8
        let inSight = stage.width > 0 && stage.insetBy(dx: min(room, stage.width / 2 - 1), dy: min(room, stage.height / 2 - 1)).contains(dial.position)
        if inSight || Date() > entryDeadline { enter() }
    }

    /// The day opens along the ring, and the sun comes round from sunrise to where it is now, or the moon from sunset.
    private func enter() {
        isEntering = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overHand.opacity = 1
        changeGuard()
        bandsMask.strokeEnd = 1
        CATransaction.commit()
        guard !UIAccessibility.isReduceMotionEnabled, let first = day.first, let last = day.last else { return }
        let open = CABasicAnimation(keyPath: "strokeEnd")
        open.fromValue = 0
        open.toValue = 1
        open.duration = 1.1
        open.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.15, 1)
        bandsMask.add(open, forKey: "open")
        // the sun from sunrise and the moon from sunset, always the way the sun goes, be it more than half round
        let way = (azimuth - (isSunUp ? first.from : last.to)).truncatingRemainder(dividingBy: 360)
        roll(from: azimuth - (way < 0 ? way + 360 : way), duration: 1.1)
    }

    private func breathe() {
        guard !UIAccessibility.isReduceMotionEnabled, glow.animation(forKey: "breathe") == nil else { return }
        let breath = CABasicAnimation(keyPath: "transform.scale")
        breath.fromValue = 0.82
        breath.toValue = 1.12
        breath.duration = 1.7
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        glow.add(breath, forKey: "breathe")
    }
}
