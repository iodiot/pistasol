import Foundation
import Observation
import os
import PistaSolKit
import WeatherKit

/// Weather and air per club and local day, cached in memory; failures are retried after 10 minutes.
@Observable @MainActor
final class WeatherStore {
    enum State: Equatable {
        case loading
        case loaded(ForecastDay?)     // nil: no forecast for that day (past or beyond the horizon)
        case failed
    }

    private(set) var weather: [String: State] = [:]
    private(set) var air: [String: [AirQuality]] = [:]
    private(set) var attribution: WeatherAttribution?
    private var failedAt: [String: Date] = [:]
    private let provider: any WeatherProvider
    private let airClient: AirClient
    private let log = Logger(subsystem: "io.github.iodiot.pistasol", category: "weather")

    init(provider: any WeatherProvider, airClient: AirClient) {
        self.provider = provider
        self.airClient = airClient
    }

    static func key(_ place: String, _ day: Date, _ tz: TimeZone) -> String {
        "\(place)|\(Int(localDayRange(containing: day, timeZone: tz).start.timeIntervalSince1970))"
    }

    func state(place: String, day: Date, timeZone: TimeZone) -> State? { weather[Self.key(place, day, timeZone)] }
    func airQuality(place: String, day: Date, timeZone: TimeZone) -> [AirQuality] { air[Self.key(place, day, timeZone)] ?? [] }

    /// Loads once per place and day; call freely from views.
    func load(place: String, at location: GeoPoint, day: Date, timeZone: TimeZone) {
        let key = Self.key(place, day, timeZone)
        if let s = weather[key], s != .failed { return }
        if let failed = failedAt[key], Date().timeIntervalSince(failed) < 600 { return }
        weather[key] = .loading
        let provider = provider, airClient = airClient
        Task {
            do {
                let w = try await provider.day(for: location, day: day, timeZone: timeZone)
                weather[key] = .loaded(w)
                log.notice("weather loaded \(place, privacy: .public) hours=\(w?.hours.count ?? 0)")
            } catch {
                weather[key] = .failed
                failedAt[key] = Date()
                log.error("weather failed \(place, privacy: .public): \(String(describing: error), privacy: .public)")
            }
            if let a = try? await airClient.day(lat: location.lat, lon: location.lon, day: day, timeZone: timeZone) {
                air[key] = a
                log.notice("air loaded \(place, privacy: .public)")
            }
            if attribution == nil { attribution = try? await WeatherService.shared.attribution }
        }
    }
}
