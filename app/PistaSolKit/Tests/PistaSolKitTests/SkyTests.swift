import Foundation
import Testing
@testable import PistaSolKit

private let start = Date(timeIntervalSince1970: 1_797_033_600)   // a midnight, whole hours from it
private func hour(_ h: Int, _ symbol: String, cover: Double? = nil, rain: Double = 0) -> HourlyWeather {
    HourlyWeather(date: start.addingTimeInterval(Double(h) * 3600), temperatureC: 15, feelsLikeC: 15, windKmh: 5, gustKmh: 9, windFromDeg: 0,
                  rainChance: rain > 0 ? 0.8 : 0, rainMm: rain, uvIndex: 1, symbol: symbol, cloudCover: cover)
}

struct SkyTests {
    @Test func whatFallsHidesTheSun() {
        #expect(hour(12, "cloud.rain", cover: 0.9, rain: 1).sky == .rain)
        #expect(hour(12, "cloud.heavyrain").sky == .rain)
        #expect(hour(12, "cloud.drizzle").sky == .rain)
        #expect(hour(12, "cloud.snow").sky == .snow)
        #expect(hour(12, "cloud.sleet").sky == .snow)
        #expect(hour(12, "cloud.bolt.rain").sky == .storm)
        #expect(hour(12, "cloud.fog").sky == .fog)
        for s in [Sky.rain, .snow, .storm, .fog, .cloud] { #expect(s.hidesSun) }
        #expect(!Sky.open.hidesSun)
    }

    @Test func onlyThickCloudHidesIt() {
        #expect(hour(12, "cloud", cover: 0.95).sky == .cloud)
        #expect(hour(12, "cloud", cover: 0.7).sky == .open)        // mostly cloudy: the sun comes through
        #expect(hour(12, "cloud.sun", cover: 0.5).sky == .open)
        #expect(hour(12, "wind", cover: 0.95).sky == .cloud)
        #expect(hour(12, "cloud").sky == .cloud)                   // the cover is not known, the word is "overcast"
    }

    @Test func aShowerWithTheSunOutLeavesTheSun() {
        #expect(hour(12, "cloud.sun.rain", cover: 0.5, rain: 0.4).sky == .open)
    }

    @Test func underThickCloudTheDayIsInShadeWhereItWasInTheSun() {
        let day = ForecastDay(hours: [hour(9, "sun.max", cover: 0), hour(10, "cloud.rain", cover: 1, rain: 2), hour(11, "sun.max", cover: 0.1)])
        let profile: [(Date, Exposure)] = [(9, Exposure.sun), (10, .sun), (10.5, .partly), (11, .partly), (12, .sun)]
            .map { (start.addingTimeInterval($0.0 * 3600), $0.1) }
        #expect(underSky(profile, day).map(\.1) == [.sun, .shade, .shade, .partly, .sun])   // no forecast for twelve: as it was
        #expect(underSky(profile, nil).map(\.1) == profile.map(\.1))
    }

    @Test func nightAndRoofsDoNotCareForClouds() {
        let day = ForecastDay(hours: [hour(9, "cloud", cover: 1)])
        let at = start.addingTimeInterval(9.2 * 3600)
        #expect(underSky([(at, .noSun), (at, .underRoof), (at, .unknown)], day).map(\.1) == [.noSun, .underRoof, .unknown])
    }

    @Test func aCourtUnderCloudHasNoSunInTheEyes() {
        var state = CourtSunState(exposure: .sun, shadedShare: 0.1, shadedShareWithWalls: 0.2, sunInEyes: .a, sunInEyesUntil: start,
                                  sun: SunPosition(azimuthDeg: 180, altitudeDeg: 20))
        state.hideSun()
        #expect(state.exposure == .shade && state.sunInEyes == nil && state.sunInEyesUntil == nil)
    }

    @Test func theNoteSaysWhenTheCloudsCome() {
        let times = SunTimes(sunrise: start, sunset: start.addingTimeInterval(18 * 3600))
        let profile: [(Date, Exposure)] = [(9, Exposure.sun), (10, .shade), (11, .sun)].map { (start.addingTimeInterval(Double($0.0) * 3600), $0.1) }
        func note(_ h: Double, sky: @escaping (Date) -> Sky) -> SunNote {
            let at = start.addingTimeInterval(h * 3600)
            return sunNote(at: at, exposure: profile.last { $0.0 <= at }!.1, eyes: nil, eyesUntil: nil, profile: profile, times: times, lit: nil, sky: sky)
        }
        let ten = start.addingTimeInterval(10 * 3600)
        #expect(note(9.5) { $0 < ten ? .open : .rain } == .skyFrom(.rain, ten))
        #expect(note(9.5) { _ in .open } == .shadeFrom(ten))
        #expect(note(10.5) { _ in .rain } == .sunFrom(start.addingTimeInterval(11 * 3600)))
    }

    @Test func theSunLeavesTheEyesWhenTheCloudsCome() {
        let profile: [(Date, Exposure)] = [(9, Exposure.sun), (10, .shade), (11, .sun)].map { (start.addingTimeInterval(Double($0.0) * 3600), $0.1) }
        let ten = start.addingTimeInterval(10 * 3600), nine = start.addingTimeInterval(9 * 3600)
        func eyes(until hour: Double?, sky: @escaping (Date) -> Sky) -> SunNote {
            sunNote(at: nine, exposure: .sun, eyes: .a, eyesUntil: hour.map { start.addingTimeInterval($0 * 3600) }, profile: profile,
                    times: SunTimes(), lit: nil, sky: sky)
        }
        #expect(eyes(until: 11) { $0 < ten ? .open : .rain } == .eyes(.a, until: ten))
        #expect(eyes(until: 9.5) { $0 < ten ? .open : .rain } == .eyes(.a, until: start.addingTimeInterval(9.5 * 3600)))
        #expect(eyes(until: nil) { _ in .open } == .eyes(.a, until: nil))
    }

    @Test func snowIsNotCalledRain() {
        var snow = hour(12, "cloud.snow", cover: 1)
        snow.rainChance = 0.8
        #expect(playWarnings(court: openCourt(), weather: ForecastDay(hours: [snow]), at: snow.date) == [.snowLikely(percent: 80)])
    }
}
