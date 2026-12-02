import Foundation
import PistaSolKit

/// Air quality and pollen from Open-Meteo (free, no key; the app is free and non-commercial).
struct AirClient: Sendable {
    var offline = false

    func day(lat: Double, lon: Double, day: Date, timeZone: TimeZone) async throws -> [AirQuality] {
        if offline { throw FailingWeatherProvider.Offline() }
        let (data, response) = try await URLSession.shared.data(from: openMeteoAirURL(lat: lat, lon: lon, day: day, timeZone: timeZone))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decodeOpenMeteoAir(data, timeZone: timeZone)
    }
}
