import Foundation
import Testing
@testable import PistaSolKit

let airFixture = Bundle.module.url(forResource: "open-meteo-air", withExtension: "json", subdirectory: "Fixtures")!

func hour(_ iso: String, temp: Double = 22, gust: Double = 10, wind: Double = 6, from: Double = 180,
          rain: Double = 0, mm: Double = 0, uv: Int = 3) -> HourlyWeather {
    HourlyWeather(date: utc(iso), temperatureC: temp, feelsLikeC: temp, windKmh: wind, gustKmh: gust, windFromDeg: from,
                  rainChance: rain, rainMm: mm, uvIndex: uv, symbol: "sun.max")
}

@Test func decodesOpenMeteoAir() throws {
    let rows = try decodeOpenMeteoAir(Data(contentsOf: airFixture), timeZone: madrid)
    #expect(rows.count == 24)
    let first = try #require(rows.first)
    #expect(first.europeanAQI != nil)
    #expect(clockLabel(first.date, timeZone: madrid) == "00:00")
}

@Test func openMeteoURLHasFieldsAndTimeZone() {
    let url = openMeteoAirURL(lat: 41.39, lon: 2.17, day: utc("2026-12-10T12:00:00"), timeZone: madrid).absoluteString
    #expect(url.contains("timezone=Europe/Madrid") || url.contains("timezone=Europe%2FMadrid"))
    for field in ["european_aqi", "grass_pollen", "olive_pollen", "birch_pollen"] { #expect(url.contains(field)) }
    #expect(url.contains("start_date=2026-12-10") && url.contains("end_date=2026-12-10"))
}

@Test func dayWeatherFindsTheHourAndRecentRain() {
    let day = ForecastDay(hours: [hour("2026-06-15T15:00:00", mm: 0.8), hour("2026-06-15T16:00:00", mm: 0.4),
                                 hour("2026-06-15T17:00:00", temp: 25), hour("2026-06-15T18:00:00")])
    #expect(day.hour(at: utc("2026-06-15T17:40:00"))?.temperatureC == 25)
    #expect(day.hour(at: utc("2026-06-15T21:00:00")) == nil)
    #expect(abs(day.rainInLast(hours: 3, before: utc("2026-06-15T18:00:00")) - 1.2) < 1e-9)
}

@Test func amenitiesFromPack() throws {
    let rows = try CityPack(directory: fixturePack).amenities(clubID: "way/200")
    #expect(rows.contains { $0.kind == "cafe" && $0.count == 1 })
    #expect(try CityPack(directory: fixturePack).amenities(clubID: "nope").isEmpty)
}

@Test func decodesOpenMeteoForecastHours() throws {
    let tz = TimeZone(identifier: "Europe/Madrid")!
    let json = """
    {"hourly":{"time":["2026-12-10T12:00","2026-12-10T13:00"],
     "temperature_2m":[16.4,11.0],"apparent_temperature":[15.1,9.8],
     "wind_speed_10m":[12.0,5.0],"wind_gusts_10m":[25.0,9.0],"wind_direction_10m":[315,90],
     "precipitation_probability":[10,80],"precipitation":[0.0,1.2],"uv_index":[2.6,0.0],
     "weather_code":[1,61],"is_day":[1,0]}}
    """.data(using: .utf8)!
    let day = try decodeOpenMeteoForecast(json, timeZone: tz)
    #expect(day.hours.count == 2)
    let noon = day.hours[0]
    #expect(noon.temperatureC == 16.4)
    #expect(noon.gustKmh == 9)       // from noon to one: Open-Meteo gives gusts and rain for the hour before
    #expect(noon.windFromDeg == 315)
    #expect(noon.rainChance == 0.8 && noon.rainMm == 1.2)
    #expect(noon.uvIndex == 3)
    #expect(noon.symbol == "sun.max")
    #expect(day.hours[1].symbol == "cloud.rain")
    #expect(day.hours[1].rainMm == 1.2)
    let f = DateFormatter(); f.timeZone = tz; f.dateFormat = "HH:mm"
    #expect(f.string(from: noon.date) == "12:00")
}

@Test func openMeteoForecastURLAsksForOneLocalDayWithThreeHoursBefore() {
    let tz = TimeZone(identifier: "Europe/Madrid")!
    let day = ISO8601DateFormatter().date(from: "2026-12-10T10:00:00Z")!
    let q = URLComponents(url: openMeteoForecastURL(lat: 41.34, lon: 2.12, day: day, timeZone: tz), resolvingAgainstBaseURL: false)!
        .queryItems!.reduce(into: [String: String]()) { $0[$1.name] = $1.value }
    #expect(q["start_date"] == "2026-12-09")
    #expect(q["end_date"] == "2026-12-10")
    #expect(q["timezone"] == "Europe/Madrid")
    #expect(q["wind_speed_unit"] == nil)
}
