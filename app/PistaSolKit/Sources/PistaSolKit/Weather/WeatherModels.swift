import Foundation

/// One hour of forecast for a court, in metric units.
public struct HourlyWeather: Sendable, Equatable {
    public var date: Date               // start of the hour
    public var temperatureC: Double
    public var feelsLikeC: Double
    public var windKmh: Double
    public var gustKmh: Double
    public var windFromDeg: Double      // meteorological: where the wind comes from
    public var rainChance: Double       // 0…1
    public var rainMm: Double
    public var uvIndex: Int
    public var symbol: String           // SF Symbol name
    public var cloudCover: Double?      // 0…1

    public init(date: Date, temperatureC: Double, feelsLikeC: Double, windKmh: Double, gustKmh: Double,
                windFromDeg: Double, rainChance: Double, rainMm: Double, uvIndex: Int, symbol: String, cloudCover: Double? = nil) {
        self.date = date; self.temperatureC = temperatureC; self.feelsLikeC = feelsLikeC; self.windKmh = windKmh
        self.gustKmh = gustKmh; self.windFromDeg = windFromDeg; self.rainChance = rainChance; self.rainMm = rainMm
        self.uvIndex = uvIndex; self.symbol = symbol; self.cloudCover = cloudCover
    }
}

/// Hourly forecast (and recent past hours) for one location.
public struct ForecastDay: Sendable, Equatable {
    public var hours: [HourlyWeather]   // sorted by date

    public init(hours: [HourlyWeather]) {
        self.hours = hours.sorted { $0.date < $1.date }
    }

    /// The hour containing `date`, or nil outside the covered range.
    public func hour(at date: Date) -> HourlyWeather? {
        hours.last { $0.date <= date && date < $0.date.addingTimeInterval(3600) }
    }

    /// Precipitation in the hours that ended at or before `before`, within the last `hours`.
    public func rainInLast(hours span: Double, before: Date) -> Double {
        let from = before.addingTimeInterval(-span * 3600)
        return hours.filter { $0.date >= from && $0.date < before }.reduce(0) { $0 + $1.rainMm }
    }
}

/// Where weather comes from; the app plugs in WeatherKit, tests use fixed data.
public protocol WeatherProvider: Sendable {
    /// Hourly weather for the local day of `day`, or nil when the day is beyond the forecast horizon.
    func day(for location: GeoPoint, day: Date, timeZone: TimeZone) async throws -> ForecastDay?
}

public struct AirQuality: Sendable, Equatable {
    public var date: Date
    public var europeanAQI: Int?
    public var grassPollen: Double?
    public var olivePollen: Double?
    public var birchPollen: Double?
}

public struct Amenity: Sendable, Equatable {
    public var kind: String
    public var count: Int
    public var nearestM: Double
    public var source: String
}
