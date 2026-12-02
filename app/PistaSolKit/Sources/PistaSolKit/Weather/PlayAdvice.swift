import Foundation

public let windyGustKmh = 30.0
public let rainLikelyChance = 0.4
public let wetCourtMm = 0.2
public let wetCourtHours = 3.0
public let highUVIndex = 8
public let heatC = 32.0
public let calmWindKmh = 8.0

public enum PlayWarning: Sendable, Equatable {
    case windy(gustKmh: Int), rainLikely(percent: Int), wetCourt(hoursAgo: Int), highUV(Int), heat(Int)
}

public enum CourtWind: Sendable, Equatable {
    case calm
    case along(from: CourtEnd, kmh: Int)
    case across(kmh: Int)
    case diagonal(from: CourtEnd, kmh: Int)
}

private func angleBetween(_ a: Double, _ b: Double) -> Double {
    let d = abs((a - b).truncatingRemainder(dividingBy: 360))
    return d > 180 ? 360 - d : d
}

/// Wind relative to the court axis; nil under a roof or without a reliable orientation.
public func courtWind(court: Court, weather: HourlyWeather) -> CourtWind? {
    guard !court.isUnderRoof, court.hasReliableOrientation, let bearing = court.bearingDeg else { return nil }
    let kmh = Int(weather.windKmh.rounded())
    guard weather.windKmh >= calmWindKmh else { return .calm }
    // End A lies in direction bearing + 180 from the centre, end B in direction bearing.
    let fromA = angleBetween(weather.windFromDeg, bearing + 180)
    let fromB = angleBetween(weather.windFromDeg, bearing)
    let nearer: CourtEnd = fromA <= fromB ? .a : .b
    let offAxis = min(fromA, fromB)
    if offAxis <= 30 { return .along(from: nearer, kmh: kmh) }
    if offAxis >= 60 { return .across(kmh: kmh) }
    return .diagonal(from: nearer, kmh: kmh)
}

/// Things that affect play at `at`. Indoor or covered courts only get the heat warning.
public func playWarnings(court: Court, weather: ForecastDay, at: Date) -> [PlayWarning] {
    guard let h = weather.hour(at: at) else { return [] }
    var out: [PlayWarning] = []
    if !court.isUnderRoof {
        if h.gustKmh >= windyGustKmh { out.append(.windy(gustKmh: Int(h.gustKmh.rounded()))) }
        if h.rainChance >= rainLikelyChance { out.append(.rainLikely(percent: Int((h.rainChance * 100).rounded()))) }
        let hourStart = h.date
        if weather.rainInLast(hours: wetCourtHours, before: hourStart) >= wetCourtMm,
           let last = weather.hours.last(where: { $0.date < hourStart && $0.rainMm > 0 }) {
            let ago = max(1, Int((at.timeIntervalSince(last.date.addingTimeInterval(3600)) / 3600).rounded(.up)))
            out.append(.wetCourt(hoursAgo: ago))
        }
        if h.uvIndex >= highUVIndex { out.append(.highUV(h.uvIndex)) }
    }
    if h.temperatureC >= heatC { out.append(.heat(Int(h.temperatureC.rounded()))) }
    return out
}

public struct BestTime: Sendable, Equatable {
    public var start: Date
    public var end: Date
    public var exposure: Exposure
    public var temperatureC: Double?
    public var windWord: String?
}

/// Opening interval on the local day of `day` for simple OSM `opening_hours` ("Mo-Su 08:00-23:00; Sa 09:00-14:00").
/// nil when the value cannot be read (treated as always open by callers).
public func openInterval(_ openingHours: String?, on day: Date, timeZone: TimeZone) -> (start: Date, end: Date)? {
    guard let text = openingHours?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let names = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    let weekday = (cal.component(.weekday, from: day) + 5) % 7      // Mon = 0
    let start = cal.startOfDay(for: day)
    for rule in text.split(separator: ";") {
        let parts = rule.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { continue }
        var days = Set<Int>()
        for spec in parts[0].split(separator: ",") {
            let ends = spec.split(separator: "-").compactMap { names.firstIndex(of: String($0)) }
            if ends.count == 1 { days.insert(ends[0]) }
            else if ends.count == 2 {
                var d = ends[0]
                while true { days.insert(d); if d == ends[1] { break }; d = (d + 1) % 7 }
            }
        }
        guard days.contains(weekday) else { continue }
        let times = parts[1].split(separator: "-").map { $0.split(separator: ":").compactMap { Int($0) } }
        guard times.count == 2, times[0].count == 2, times[1].count == 2,
              let a = cal.date(bySettingHour: times[0][0], minute: times[0][1], second: 0, of: start),
              let b = cal.date(bySettingHour: min(times[1][0], 23), minute: times[1][0] >= 24 ? 59 : times[1][1], second: 0, of: start)
        else { continue }
        return (a, b)
    }
    return nil
}

/// Longest stretch (≥ 30 min) from max(from, 08:00) to 22:00 local with the court shaded (or under a roof, or lit after
/// dark), no likely rain, gusts below the windy limit and, when known, the club open. Ties go to the earliest.
public func bestTime(court: Court, profile: [(Date, Exposure)], weather: ForecastDay?, openingHours: String?,
                     from: Date, timeZone: TimeZone) -> BestTime? {
    guard let first = profile.first?.0 else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let dayStart = cal.startOfDay(for: first)
    guard let eight = cal.date(bySettingHour: 8, minute: 0, second: 0, of: dayStart),
          let ten = cal.date(bySettingHour: 22, minute: 0, second: 0, of: dayStart) else { return nil }
    let windowStart = max(from, eight)
    let open = openInterval(openingHours, on: dayStart, timeZone: timeZone)

    func good(_ t: Date, _ e: Exposure) -> Bool {
        guard t >= windowStart, t.addingTimeInterval(900) <= ten else { return false }
        if let open, t < open.start || t.addingTimeInterval(900) > open.end { return false }
        let sunOK: Bool = switch e {
        case .shade, .partly, .underRoof: true
        case .noSun: court.lit == true || court.isUnderRoof
        case .sun: court.isUnderRoof
        case .unknown: false
        }
        guard sunOK else { return false }
        if let h = weather?.hour(at: t), !court.isUnderRoof {
            if h.rainChance >= rainLikelyChance || h.gustKmh >= windyGustKmh { return false }
        }
        return true
    }

    var best: Range<Int>?
    var runStart: Int?
    for i in 0...profile.count {
        let ok = i < profile.count && good(profile[i].0, profile[i].1)
        if ok, runStart == nil { runStart = i }
        if !ok, let s = runStart {
            if i - s >= 2, best == nil || (i - s) > best!.count { best = s..<i }
            runStart = nil
        }
    }
    guard let r = best else { return nil }
    let slice = profile[r]
    let shadeSteps = slice.filter { $0.1 == .shade }.count
    let exposure: Exposure = shadeSteps * 2 >= slice.count ? .shade
        : slice.contains { $0.1 == .partly } ? .partly : slice.first!.1
    let hours = slice.compactMap { weather?.hour(at: $0.0) }
    let temp = hours.isEmpty ? nil : hours.map(\.temperatureC).reduce(0, +) / Double(hours.count)
    let wind = hours.map(\.windKmh).max()
    let word = wind.map { $0 < 12 ? "light" : $0 < 25 ? "moderate" : "strong" }
    return BestTime(start: slice.first!.0, end: slice.last!.0.addingTimeInterval(900), exposure: exposure,
                    temperatureC: temp, windWord: word)
}
