import CoreLocation
import Foundation
import PistaSolKit
import WeatherKit

/// Hourly weather from Apple WeatherKit for today and the forecast days ahead; nil for past days and beyond the horizon.
struct WeatherKitProvider: WeatherProvider {
    static let horizonDays = 9.0

    func day(for location: GeoPoint, day: Date, timeZone: TimeZone) async throws -> ForecastDay? {
        let (start, end) = localDayRange(containing: day, timeZone: timeZone)
        let today = localDayRange(containing: .now, timeZone: timeZone).start
        guard start >= today, start < today.addingTimeInterval(Self.horizonDays * 86_400) else { return nil }
        let place = CLLocation(latitude: location.lat, longitude: location.lon)
        // three hours before the day too, so "rained N h ago" works in the morning
        let hours = try await WeatherService.shared.weather(
            for: place, including: .hourly(startDate: start.addingTimeInterval(-3 * 3600), endDate: end))
        return ForecastDay(hours: hours.forecast.map { h in
            HourlyWeather(date: h.date,
                          temperatureC: h.temperature.converted(to: .celsius).value,
                          feelsLikeC: h.apparentTemperature.converted(to: .celsius).value,
                          windKmh: h.wind.speed.converted(to: .kilometersPerHour).value,
                          gustKmh: h.wind.gust?.converted(to: .kilometersPerHour).value ?? h.wind.speed.converted(to: .kilometersPerHour).value,
                          windFromDeg: h.wind.direction.converted(to: .degrees).value,
                          rainChance: h.precipitationChance,
                          rainMm: h.precipitationAmount.converted(to: .millimeters).value,
                          uvIndex: h.uvIndex.value,
                          symbol: h.symbolName, cloudCover: h.cloudCover)
        })
    }
}

/// Hourly weather from Open-Meteo (free, no key, CC BY 4.0); used when WeatherKit is not available.
struct OpenMeteoProvider: WeatherProvider {
    static let horizonDays = 15.0

    func day(for location: GeoPoint, day: Date, timeZone: TimeZone) async throws -> ForecastDay? {
        let start = localDayRange(containing: day, timeZone: timeZone).start
        let today = localDayRange(containing: .now, timeZone: timeZone).start
        guard start >= today, start < today.addingTimeInterval(Self.horizonDays * 86_400) else { return nil }
        let url = openMeteoForecastURL(lat: location.lat, lon: location.lon, day: day, timeZone: timeZone)
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decodeOpenMeteoForecast(data, timeZone: timeZone)
    }
}

/// Fixed weather for screenshots and offline testing (launch argument -PSFakeWeather calm|still|windy|gale|rain|snow|mixed).
struct FakeWeatherProvider: WeatherProvider {
    let kind: String

    func day(for location: GeoPoint, day: Date, timeZone: TimeZone) async throws -> ForecastDay? {
        let (start, _) = localDayRange(containing: day, timeZone: timeZone)
        return ForecastDay(hours: (-3..<24).map { h in
            let t = start.addingTimeInterval(Double(h) * 3600)
            let warm = 18 + 8 * sin(Double(h - 8) / 12 * .pi)
            switch kind {
            case "windy":
                return HourlyWeather(date: t, temperatureC: warm, feelsLikeC: warm - 3, windKmh: 26, gustKmh: 41, windFromDeg: 315,
                                     rainChance: 0.05, rainMm: 0, uvIndex: h > 10 && h < 16 ? 7 : 2, symbol: "wind")
            case "still":
                return HourlyWeather(date: t, temperatureC: warm, feelsLikeC: warm, windKmh: 5, gustKmh: 9, windFromDeg: 90,
                                     rainChance: 0.05, rainMm: 0, uvIndex: h > 10 && h < 16 ? 6 : 1, symbol: "sun.max")
            case "gale":
                return HourlyWeather(date: t, temperatureC: warm - 2, feelsLikeC: warm - 6, windKmh: 36, gustKmh: 55, windFromDeg: 0,
                                     rainChance: 0.1, rainMm: 0, uvIndex: h > 10 && h < 16 ? 5 : 1, symbol: "wind")
            case "snow":
                return HourlyWeather(date: t, temperatureC: -1, feelsLikeC: -4, windKmh: 10, gustKmh: 18, windFromDeg: 20,
                                     rainChance: 0.8, rainMm: 1, uvIndex: 1, symbol: "cloud.snow", cloudCover: 1)
            case "mixed":   // clear till one, then cloud, then rain, a storm and the sun again
                let symbol = h < 13 ? "sun.max" : h < 14 ? "cloud" : h < 15 ? "cloud.rain" : h < 16 ? "cloud.bolt.rain" : h < 18 ? "cloud.sun" : "moon.stars"
                let isWet = h == 14 || h == 15
                return HourlyWeather(date: t, temperatureC: warm, feelsLikeC: warm, windKmh: 9, gustKmh: 15, windFromDeg: 135,
                                     rainChance: isWet ? 0.8 : 0.1, rainMm: isWet ? 2 : 0, uvIndex: 3, symbol: symbol,
                                     cloudCover: h < 13 ? 0.1 : h < 16 ? 0.95 : 0.4)
            case "rain":
                return HourlyWeather(date: t, temperatureC: warm - 3, feelsLikeC: warm - 4, windKmh: 14, gustKmh: 24, windFromDeg: 200,
                                     rainChance: h < 17 ? 0.7 : 0.2, rainMm: h < 17 ? 1.1 : 0, uvIndex: 1, symbol: h < 17 ? "cloud.rain" : "cloud")
            default:
                return HourlyWeather(date: t, temperatureC: warm, feelsLikeC: warm + 1, windKmh: 11, gustKmh: 19, windFromDeg: 135,
                                     rainChance: 0.05, rainMm: 0, uvIndex: h > 10 && h < 16 ? 8 : 2, symbol: h > 7 && h < 20 ? "sun.max" : "moon.stars")
            }
        })
    }
}

struct FailingWeatherProvider: WeatherProvider {
    struct Offline: Error {}
    func day(for location: GeoPoint, day: Date, timeZone: TimeZone) async throws -> ForecastDay? { throw Offline() }
}
