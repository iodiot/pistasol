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
