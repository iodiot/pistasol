import Foundation

public struct SunPosition: Sendable, Equatable {
    /// Compass azimuth in degrees: 0 = north, clockwise.
    public var azimuthDeg: Double
    /// Geometric altitude above the horizon in degrees, without refraction.
    public var altitudeDeg: Double
    public var isUp: Bool { altitudeDeg > 0 }

    public init(azimuthDeg: Double, altitudeDeg: Double) {
        self.azimuthDeg = azimuthDeg
        self.altitudeDeg = altitudeDeg
    }
}

private func rad(_ d: Double) -> Double { d * .pi / 180 }
private func deg(_ r: Double) -> Double { r * 180 / .pi }

/// NOAA solar position algorithm (accurate to well under 0.1° for current dates).
public func sunPosition(at date: Date, lat: Double, lon: Double) -> SunPosition {
    let jd = date.timeIntervalSince1970 / 86_400 + 2_440_587.5
    let t = (jd - 2_451_545) / 36_525

    let l0 = (280.46646 + t * (36_000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
    let m = 357.52911 + t * (35_999.05029 - 0.0001537 * t)
    let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
    let c = sin(rad(m)) * (1.914602 - t * (0.004817 + 0.000014 * t))
        + sin(rad(2 * m)) * (0.019993 - 0.000101 * t)
        + sin(rad(3 * m)) * 0.000289
    let omega = 125.04 - 1_934.136 * t
    let lambda = l0 + c - 0.00569 - 0.00478 * sin(rad(omega))
    let eps0 = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
    let eps = eps0 + 0.00256 * cos(rad(omega))
    let decl = asin(sin(rad(eps)) * sin(rad(lambda)))

    let y = pow(tan(rad(eps / 2)), 2)
    let eqTime = 4 * deg(y * sin(2 * rad(l0)) - 2 * e * sin(rad(m))
        + 4 * e * y * sin(rad(m)) * cos(2 * rad(l0))
        - 0.5 * y * y * sin(4 * rad(l0)) - 1.25 * e * e * sin(2 * rad(m)))

    let secondsOfDay = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400)
    let minutesUTC = (secondsOfDay < 0 ? secondsOfDay + 86_400 : secondsOfDay) / 60
    var trueSolarTime = (minutesUTC + eqTime + 4 * lon).truncatingRemainder(dividingBy: 1_440)
    if trueSolarTime < 0 { trueSolarTime += 1_440 }
    let hourAngle = rad(trueSolarTime / 4 - 180)

    let latR = rad(lat)
    let cosZenith = min(1, max(-1, sin(latR) * sin(decl) + cos(latR) * cos(decl) * cos(hourAngle)))
    let altitude = 90 - deg(acos(cosZenith))
    var azimuth = deg(atan2(sin(hourAngle), cos(hourAngle) * sin(latR) - tan(decl) * cos(latR))) + 180
    azimuth = azimuth.truncatingRemainder(dividingBy: 360)
    if azimuth < 0 { azimuth += 360 }
    return SunPosition(azimuthDeg: azimuth, altitudeDeg: altitude)
}

/// How dark the map is drawn, 0 (day) to 1 (night): it begins while the sun is a few degrees up and deepens through
/// dusk to full night at the end of civil twilight, 6° below the horizon, easing in and out rather than switching.
public func nightDarkness(altitudeDeg: Double) -> Double {
    let start = 3.0, end = -6.0
    let t = min(1, max(0, (start - altitudeDeg) / (start - end)))
    return t * t * (3 - 2 * t)
}

/// How far dusk has gone, 0 at sunset to 1 at the end of civil twilight (6° below the horizon), eased: courts keep
/// the colour of shade at sunset and turn to night colours through dusk instead of switching.
public func duskProgress(altitudeDeg: Double) -> Double {
    let t = min(1, max(0, -altitudeDeg / 6))
    return t * t * (3 - 2 * t)
}
