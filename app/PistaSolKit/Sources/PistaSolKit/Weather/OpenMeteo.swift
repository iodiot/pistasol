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
