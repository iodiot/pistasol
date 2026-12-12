import Foundation

private struct OpenMeteoAirResponse: Decodable {
    struct Hourly: Decodable {
        var time: [String]
        var european_aqi: [Int?]?
        var grass_pollen: [Double?]?
        var olive_pollen: [Double?]?
        var birch_pollen: [Double?]?
    }
    var hourly: Hourly
}

/// Air quality and pollen for one local day from the free Open-Meteo air-quality API.
public func openMeteoAirURL(lat: Double, lon: Double, day: Date, timeZone: TimeZone) -> URL {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = timeZone
    f.dateFormat = "yyyy-MM-dd"
    let d = f.string(from: day)
    var c = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")!
    c.queryItems = [
        URLQueryItem(name: "latitude", value: String(format: "%.4f", lat)),
        URLQueryItem(name: "longitude", value: String(format: "%.4f", lon)),
        URLQueryItem(name: "hourly", value: "european_aqi,grass_pollen,olive_pollen,birch_pollen"),
        URLQueryItem(name: "timezone", value: timeZone.identifier),
        URLQueryItem(name: "start_date", value: d),
        URLQueryItem(name: "end_date", value: d),
    ]
    return c.url!
}

/// Decodes the hourly response; times are local to `timeZone` ("2026-12-10T00:00").
public func decodeOpenMeteoAir(_ data: Data, timeZone: TimeZone) throws -> [AirQuality] {
    let r = try JSONDecoder().decode(OpenMeteoAirResponse.self, from: data)
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = timeZone
    f.dateFormat = "yyyy-MM-dd'T'HH:mm"
    let h = r.hourly
    return h.time.enumerated().compactMap { i, t in
        guard let date = f.date(from: t) else { return nil }
        func at<T>(_ a: [T?]?) -> T? { a.flatMap { i < $0.count ? $0[i] : nil } }
        return AirQuality(date: date, europeanAQI: at(h.european_aqi), grassPollen: at(h.grass_pollen),
                          olivePollen: at(h.olive_pollen), birchPollen: at(h.birch_pollen))
    }
}

private struct OpenMeteoForecastResponse: Decodable {
    struct Hourly: Decodable {
        var time: [String]
        var temperature_2m: [Double?]
        var apparent_temperature: [Double?]
        var wind_speed_10m: [Double?]
        var wind_gusts_10m: [Double?]
        var wind_direction_10m: [Double?]
        var precipitation_probability: [Double?]
        var precipitation: [Double?]
        var uv_index: [Double?]
        var weather_code: [Int?]
        var is_day: [Int?]
        var cloud_cover: [Double?]?
    }
    var hourly: Hourly
}

/// Hourly forecast for one local day and the evening before (for "rained N h ago"), from the free Open-Meteo API.
public func openMeteoForecastURL(lat: Double, lon: Double, day: Date, timeZone: TimeZone) -> URL {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = timeZone
    f.dateFormat = "yyyy-MM-dd"
    let start = localDayRange(containing: day, timeZone: timeZone).start
    var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
    c.queryItems = [
        URLQueryItem(name: "latitude", value: String(format: "%.4f", lat)),
        URLQueryItem(name: "longitude", value: String(format: "%.4f", lon)),
        URLQueryItem(name: "hourly", value: "temperature_2m,apparent_temperature,wind_speed_10m,wind_gusts_10m,wind_direction_10m,"
                     + "precipitation_probability,precipitation,uv_index,weather_code,is_day,cloud_cover"),
        URLQueryItem(name: "timezone", value: timeZone.identifier),
        URLQueryItem(name: "start_date", value: f.string(from: start.addingTimeInterval(-3600))),
        URLQueryItem(name: "end_date", value: f.string(from: start)),
    ]
    return c.url!
}

/// SF Symbol for a WMO weather code.
func symbolForWMO(_ code: Int, isDay: Bool) -> String {
    switch code {
    case 0, 1: return isDay ? "sun.max" : "moon.stars"   // clear, mainly clear
    case 2: return isDay ? "cloud.sun" : "cloud.moon"
    case 3: return "cloud"
    case 45, 48: return "cloud.fog"
    case 51...57: return "cloud.drizzle"
    case 61...67, 80...82: return "cloud.rain"
    case 71...77, 85, 86: return "cloud.snow"
    case 95...99: return "cloud.bolt.rain"
    default: return "cloud"
    }
}

/// Decodes the hourly forecast; times are local to `timeZone`. Hours with missing core values are skipped.
public func decodeOpenMeteoForecast(_ data: Data, timeZone: TimeZone) throws -> ForecastDay {
    let h = try JSONDecoder().decode(OpenMeteoForecastResponse.self, from: data).hourly
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = timeZone
    f.dateFormat = "yyyy-MM-dd'T'HH:mm"
    return ForecastDay(hours: h.time.enumerated().compactMap { i, t in
        func at<T>(_ i: Int, _ a: [T?]) -> T? { i < a.count ? a[i] : nil }
        func at<T>(_ a: [T?]) -> T? { at(i, a) }
        // rain and gusts are those of the hour that ends then: this hour's come with the next
        func ahead<T>(_ a: [T?]) -> T? { at(i + 1, a) ?? at(a) }
        guard let date = f.date(from: t), let temp = at(h.temperature_2m), let wind = at(h.wind_speed_10m) else { return nil }
        return HourlyWeather(date: date, temperatureC: temp, feelsLikeC: at(h.apparent_temperature) ?? temp,
                             windKmh: wind, gustKmh: ahead(h.wind_gusts_10m) ?? wind,
                             windFromDeg: at(h.wind_direction_10m) ?? 0,
                             rainChance: (ahead(h.precipitation_probability) ?? 0) / 100,
                             rainMm: ahead(h.precipitation) ?? 0,
                             uvIndex: Int((at(h.uv_index) ?? 0).rounded()),
                             symbol: symbolForWMO(at(h.weather_code) ?? 3, isDay: (at(h.is_day) ?? 1) == 1),
                             cloudCover: h.cloud_cover.flatMap { at($0) }.map { $0 / 100 })
    })
}
