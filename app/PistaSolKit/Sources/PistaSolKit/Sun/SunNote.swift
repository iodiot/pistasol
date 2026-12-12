import Foundation

/// The one thing about the sun worth knowing at a moment, for the line under the time: there always is one.
public enum SunNote: Sendable, Equatable {
    /// The sun is in the eyes of those who play from this end.
    case eyes(CourtEnd, until: Date?)
    /// The court is in the sun until this comes over it.
    case skyFrom(Sky, Date)
    /// The court is in the sun until shade comes over a part of it.
    case shadeFrom(Date)
    case sunUntilSunset(Date)
    /// Partly in the shade, until the rest is too.
    case allShadeFrom(Date)
    /// Partly in the shade, until none is.
    case allSunFrom(Date)
    /// In the shade until the sun comes.
    case sunFrom(Date)
    case noMoreSun
    /// Before sunrise; `here` is when the sun reaches the court.
    case sunrise(Date, here: Date?)
    /// After sunset, where it is known whether there are lights.
    case lights(Bool)
    case sunset(Date)
    case sheltered
    case nothing
}

/// `profile` is the court's day from `dayProfile`, under the clouds there are (`underSky`), or empty while that is being
/// worked out; `sky` is what the forecast has for a time.
public func sunNote(at date: Date, exposure: Exposure, eyes: CourtEnd?, eyesUntil: Date?, profile: [(Date, Exposure)],
                    times: SunTimes, lit: Bool?, sky: (Date) -> Sky = { _ in .open }) -> SunNote {
    if exposure == .underRoof { return .sheltered }
    let ahead = profile.filter { $0.0 > date }
    if let eyes {
        // no longer than till the clouds come
        let clouds = ahead.first { sky($0.0).hidesSun }?.0
        return .eyes(eyes, until: [eyesUntil, clouds].compactMap { $0 }.min())
    }
    func next(_ wanted: Exposure...) -> Date? { ahead.first { wanted.contains($0.1) }?.0 }
    let sunset = times.sunset.map(SunNote.sunset) ?? .nothing
    if exposure == .noSun {
        if let sunrise = times.sunrise, date < sunrise { return .sunrise(sunrise, here: next(.sun, .partly)) }
        return lit.map(SunNote.lights) ?? sunset
    }
    guard !ahead.isEmpty, let change = ahead.first(where: { $0.1 != exposure }) else { return sunset }
    if exposure == .sun || exposure == .partly, change.1 == .shade, case let coming = sky(change.0), coming.hidesSun {
        return .skyFrom(coming, change.0)
    }
    switch (exposure, change.1) {
    case (.sun, .partly), (.sun, .shade): return .shadeFrom(change.0)
    case (.sun, _), (.partly, .noSun): return times.sunset.map(SunNote.sunUntilSunset) ?? .nothing
    case (.partly, .shade): return .allShadeFrom(change.0)
    case (.partly, .sun): return .allSunFrom(change.0)
    case (.shade, _): return next(.sun, .partly).map(SunNote.sunFrom) ?? .noMoreSun
    default: return sunset
    }
}
