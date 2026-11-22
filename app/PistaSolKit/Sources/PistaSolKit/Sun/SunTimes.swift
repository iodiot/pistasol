import Foundation

public struct SunTimes: Sendable, Equatable {
    public var sunrise: Date?
    public var sunset: Date?
    /// Evening golden hour: the sun drops below 6°.
    public var goldenHourStart: Date?
}

/// Apparent sunrise/sunset altitude (refraction + solar radius).
public let horizonAltitudeDeg = -0.833
public let goldenHourAltitudeDeg = 6.0

/// Start and end of the local calendar day containing `date` (23 or 25 hours on DST switch days).
public func localDayRange(containing date: Date, timeZone: TimeZone) -> (start: Date, end: Date) {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let start = cal.startOfDay(for: date)
    let end = cal.date(byAdding: .day, value: 1, to: start)!
    return (start, end)
}

/// Sunrise, sunset and golden hour on the local day containing `day`, found by a one-minute search.
public func sunTimes(on day: Date, lat: Double, lon: Double, timeZone: TimeZone) -> SunTimes {
    let (start, end) = localDayRange(containing: day, timeZone: timeZone)
    var result = SunTimes()
    var previous = sunPosition(at: start, lat: lat, lon: lon).altitudeDeg
    var time = start.addingTimeInterval(60)
    while time <= end {
        let altitude = sunPosition(at: time, lat: lat, lon: lon).altitudeDeg
        if result.sunrise == nil, previous < horizonAltitudeDeg, altitude >= horizonAltitudeDeg { result.sunrise = time }
        if previous >= horizonAltitudeDeg, altitude < horizonAltitudeDeg { result.sunset = time }
        if previous >= goldenHourAltitudeDeg, altitude < goldenHourAltitudeDeg { result.goldenHourStart = time }
        previous = altitude
        time.addTimeInterval(60)
    }
    return result
}
