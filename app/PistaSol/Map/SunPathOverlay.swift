import Foundation
import MapLibre
import PistaSolKit

/// The sun's path for the day drawn as a ring around the selected court (style E, from concept C).
enum SunPathOverlay {
    static let radiusM = 45.0

    /// Wind arrow across the court, pointing where the wind blows; a little longer and redder for stronger wind.
    static func windArrow(court: Court, fromDeg: Double, kmh: Double) -> [MLNShape & MLNFeature] {
        let proj = LocalProjection(origin: court.center)
        let to = (fromDeg + 180) * .pi / 180
        let d = LocalPoint(x: sin(to), y: cos(to)), n = LocalPoint(x: d.y, y: -d.x)
        let length = 12 + min(kmh, 40) * 0.25             // about a court long: 14 m light … 22 m at 40 km/h
        let tail = d * (-length / 2), tip = d * (length / 2)
        let head = 3.5 + length * 0.1
        let back = tip - d * head
        let attributes = ["kind": "wind", "strength": windStrength(kmh: kmh).rawValue]
        return [ShadowFeatures.line([tail, tip].map(proj.unproject), attributes: attributes),
                ShadowFeatures.line([back + n * (head * 0.6), tip, back - n * (head * 0.6)].map(proj.unproject),
                                    attributes: attributes)]
    }

    static func features(court: Court, date: Date, timeZone: TimeZone) -> [MLNShape & MLNFeature] {
        let proj = LocalProjection(origin: court.center)
        func at(azimuth: Double, radius: Double) -> GeoPoint {
            let a = azimuth * .pi / 180
            return proj.unproject(LocalPoint(x: sin(a) * radius, y: cos(a) * radius))
        }
        var shapes: [MLNShape & MLNFeature] = []
        let ring = (0...72).map { at(azimuth: Double($0) * 5, radius: radiusM) }
        shapes.append(ShadowFeatures.line(ring, attributes: ["kind": "ring"]))
        shapes.append(ShadowFeatures.line([at(azimuth: 0, radius: radiusM), at(azimuth: 0, radius: radiusM + 9)],
                                          attributes: ["kind": "north"]))

        let (start, end) = localDayRange(containing: date, timeZone: timeZone)
        var arc: [GeoPoint] = []
        var t = start
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        while t < end {
            let sun = sunPosition(at: t, lat: court.center.lat, lon: court.center.lon)
            if sun.isUp {
                let p = at(azimuth: sun.azimuthDeg, radius: radiusM * (1 - sun.altitudeDeg / 90))
                arc.append(p)
                let comps = cal.dateComponents([.hour, .minute], from: t)
                if comps.minute == 0, (comps.hour ?? 1) % 2 == 0 {
                    shapes.append(ShadowFeatures.point(p, attributes: ["kind": "tick"]))
                }
            }
            t.addTimeInterval(900)
        }
        if arc.count >= 2 { shapes.append(ShadowFeatures.line(arc, attributes: ["kind": "arc"])) }
        let now = sunPosition(at: date, lat: court.center.lat, lon: court.center.lon)
        if now.isUp {
            let sunPoint = at(azimuth: now.azimuthDeg, radius: radiusM * (1 - now.altitudeDeg / 90))
            shapes.append(ShadowFeatures.point(sunPoint, attributes: ["kind": "sun"]))
            shapes.append(ShadowFeatures.line([sunPoint, court.center], attributes: ["kind": "ray"]))
        }
        return shapes
    }
}
