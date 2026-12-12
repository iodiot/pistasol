import Foundation

/// What a court gets from the sun, as the ring round it and the time slider colour it.
public enum CourtLight: Sendable, Equatable {
    /// In the sun, if only partly.
    case sun
    case shade
    case roof

    init?(_ exposure: Exposure) {
        switch exposure {
        case .sun, .partly: self = .sun
        case .shade: self = .shade
        case .underRoof, .unknown: self = .roof
        case .noSun: return nil
        }
    }
}

/// A part of the sun's way round the horizon, in degrees from north.
public struct SunRingBand: Sendable, Equatable {
    public var from: Double, to: Double
    public var light: CourtLight
}

/// The sun's way round a court through the day, from where it rises to where it sets, by what the court gets.
public func sunRingBands(profile: [(Date, Exposure)], at place: GeoPoint) -> [SunRingBand] {
    var bands: [SunRingBand] = []
    for (time, exposure) in profile {
        let sun = sunPosition(at: time, lat: place.lat, lon: place.lon)
        guard sun.isUp, let light = CourtLight(exposure) else { continue }
        guard let last = bands.indices.last else {
            bands.append(SunRingBand(from: sun.azimuthDeg, to: sun.azimuthDeg, light: light))
            continue
        }
        bands[last].to = sun.azimuthDeg   // a band goes on to where the next begins
        if bands[last].light != light { bands.append(SunRingBand(from: sun.azimuthDeg, to: sun.azimuthDeg, light: light)) }
    }
    return bands.filter { $0.to > $0.from }
}
