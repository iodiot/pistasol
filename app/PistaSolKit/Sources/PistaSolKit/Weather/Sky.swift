import Foundation

/// What is between the sun and the courts.
public enum Sky: String, Sendable, Equatable {
    /// Clear, or with clouds the sun comes through.
    case open
    case cloud, fog, rain, snow, storm

    /// No light comes straight from the sun: no court is in the sun, and nothing throws a shadow.
    public var hidesSun: Bool { self != .open }
}

/// From this share of the sky covered, the sun does not come through.
public let overcastCover = 0.85

extension HourlyWeather {
    /// From the forecast's own word for the hour (its SF Symbol) and how much of the sky is covered.
    public var sky: Sky {
        func says(_ words: String...) -> Bool { words.contains { symbol.contains($0) } }
        if says("sun", "moon") { return .open }   // "cloud.sun.rain": a shower with the sun out
        if says("bolt", "hurricane", "tropicalstorm") { return .storm }
        if says("snow", "sleet", "hail") { return .snow }
        if says("rain", "drizzle") { return .rain }
        if says("fog") { return .fog }
        if let cloudCover { return cloudCover >= overcastCover ? .cloud : .open }
        return symbol.hasPrefix("cloud") ? .cloud : .open
    }
}

/// A court's day as the clouds leave it: where they hide the sun it is in the shade. Hours with no forecast stay as
/// they are.
public func underSky(_ profile: [(Date, Exposure)], _ weather: ForecastDay?) -> [(Date, Exposure)] {
    guard let weather else { return profile }
    return profile.map { time, exposure in
        guard exposure == .sun || exposure == .partly, weather.hour(at: time)?.sky.hidesSun == true else { return (time, exposure) }
        return (time, .shade)
    }
}

extension CourtSunState {
    /// The clouds are thick: what was in the sun is in their shade.
    public mutating func hideSun() {
        if exposure == .sun || exposure == .partly { exposure = .shade }
        sunInEyes = nil
        sunInEyesUntil = nil
    }
}
