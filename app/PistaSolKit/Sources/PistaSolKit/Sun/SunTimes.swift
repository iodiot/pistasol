import Foundation

public struct SunTimes: Sendable, Equatable {
    public var sunrise: Date?
    public var sunset: Date?
    /// Evening golden hour: the sun drops below 6°.
    public var goldenHourStart: Date?

    public init(sunrise: Date? = nil, sunset: Date? = nil, goldenHourStart: Date? = nil) {
        self.sunrise = sunrise; self.sunset = sunset; self.goldenHourStart = goldenHourStart
    }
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

// MARK: - Time slider

/// Slider position: minutes elapsed since local midnight (so 23 h and 25 h days work).
public func sliderMinutes(for date: Date, timeZone: TimeZone) -> Double {
    date.timeIntervalSince(localDayRange(containing: date, timeZone: timeZone).start) / 60
}

/// The moment on the local day of `day` that is `minutes` after local midnight.
public func dateForSlider(minutes: Double, day: Date, timeZone: TimeZone) -> Date {
    localDayRange(containing: day, timeZone: timeZone).start.addingTimeInterval(minutes * 60)
}

/// Slider range in elapsed minutes: from 30 min before sunrise (or 06:00 if that is earlier) to 22:00 local.
public func sliderRange(day: Date, lat: Double, lon: Double, timeZone: TimeZone) -> ClosedRange<Double> {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let start = localDayRange(containing: day, timeZone: timeZone).start
    func wall(_ hour: Int) -> Double {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: start).map { $0.timeIntervalSince(start) / 60 } ?? Double(hour * 60)
    }
    var lower = wall(6)
    if let sunrise = sunTimes(on: day, lat: lat, lon: lon, timeZone: timeZone).sunrise {
        lower = min(lower, sunrise.timeIntervalSince(start) / 60 - 30)
    }
    return max(0, lower)...wall(22)
}

/// "18:30" in the city's local time.
public func clockLabel(_ date: Date, timeZone: TimeZone) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let c = cal.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
}

/// The same wall-clock time (hour and minute) on another local day; used when the day changes.
public func sameWallTime(as date: Date, onDayOf day: Date, timeZone: TimeZone) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let c = cal.dateComponents([.hour, .minute], from: date)
    let start = cal.startOfDay(for: day)
    return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: start) ?? start
}
