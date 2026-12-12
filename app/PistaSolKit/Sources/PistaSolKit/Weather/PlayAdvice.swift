import Foundation

public let windyGustKmh = 30.0
public let rainLikelyChance = 0.4
public let wetCourtMm = 0.2
public let wetCourtHours = 3.0
public let highUVIndex = 8
public let heatC = 32.0
public let calmWindKmh = 8.0

/// How hard the wind blows, for the colour of the wind arrow: light under 20 km/h, moderate up to 30, strong from 30.
public enum WindStrength: String, Sendable, Equatable {
    case light, moderate, strong
}

public let moderateWindKmh = 20.0
public let strongWindKmh = 30.0

public func windStrength(kmh: Double) -> WindStrength {
    kmh >= strongWindKmh ? .strong : kmh >= moderateWindKmh ? .moderate : .light
}

public enum PlayWarning: Sendable, Equatable {
    case windy(gustKmh: Int), rainLikely(percent: Int), snowLikely(percent: Int), wetCourt(hoursAgo: Int), highUV(Int), heat(Int)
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
        if h.rainChance >= rainLikelyChance {
            let percent = Int((h.rainChance * 100).rounded())
            out.append(h.sky == .snow ? .snowLikely(percent: percent) : .rainLikely(percent: percent))
        }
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
    /// The likeliest rain in the window, when no dry time was left on an open court.
    public var rainChance: Double? = nil
    /// Gusts at or above the windy limit, when there was no calmer time left.
    public var gusty = false
}

/// Opening intervals on the local day of `day` for common OSM `opening_hours` values:
/// "Mo-Fr 08:00-23:00; Sa-Su 09:00-14:30, 16:30-21:30", "Sa,Su off", "24/7", "08:00-22:00".
/// Later rules override earlier ones for the same weekday; a closing time past midnight is on the next day.
/// Returns [] when closed that day and nil when the value cannot be read (callers treat it as always open).
public func openIntervals(_ openingHours: String?, on day: Date, timeZone: TimeZone) -> [(start: Date, end: Date)]? {
    guard let text = openingHours?.trimmingCharacters(in: .whitespaces), !text.isEmpty,
          let rules = openingHoursRules(text) else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let dayStart = cal.startOfDay(for: day)
    let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart)!
    guard let today = rules.last(where: { $0.applies(on: day, calendar: cal) }) else { return [] }
    // by the clock, not by minutes run since midnight: the two differ on the days the clocks change
    func clock(_ minutes: Int) -> Date {
        let of = minutes < 24 * 60 ? dayStart : dayEnd, m = minutes % (24 * 60)
        return cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: of) ?? of.addingTimeInterval(Double(m) * 60)
    }
    return today.minutes.map { (clock($0.0), clock($0.1)) }
}

/// The best time to play from max(from, 08:00) to 22:00 local, while the club is open (when known) and there is light
/// to play by. Ideally the longest stretch (≥ 30 min) with the court shaded (or under a roof, or lit after dark), no
/// likely rain and gusts below the windy limit; ties go to the earliest. When the day has no such stretch, the best
/// hour that is left instead: shade over sun, calm over gusty, dry over wet, the driest when it rains all day, with
/// the sun, gusts or rain it brings marked. Nil only when no time to play is left that day.
public func bestTime(court: Court, profile: [(Date, Exposure)], weather: ForecastDay?, openingHours: String?,
                     from: Date, timeZone: TimeZone) -> BestTime? {
    guard let first = profile.first?.0 else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let dayStart = cal.startOfDay(for: first)
    guard let eight = cal.date(bySettingHour: 8, minute: 0, second: 0, of: dayStart),
          let ten = cal.date(bySettingHour: 22, minute: 0, second: 0, of: dayStart) else { return nil }
    let windowStart = max(from, eight)
    let open = openIntervals(openingHours, on: dayStart, timeZone: timeZone)
    let roof = court.isUnderRoof

    /// Inside the playing hours, the club open, and light to play by.
    func usable(_ t: Date, _ e: Exposure) -> Bool {
        guard t >= windowStart, t.addingTimeInterval(900) <= ten else { return false }
        if let open, !open.contains(where: { t >= $0.start && t.addingTimeInterval(900) <= $0.end }) { return false }
        return e != .noSun || court.lit == true || roof
    }
    func wet(_ t: Date) -> Double? {
        guard !roof, let h = weather?.hour(at: t), h.rainChance >= rainLikelyChance else { return nil }
        return h.rainChance
    }
    func gusts(_ t: Date) -> Bool {
        guard !roof, let h = weather?.hour(at: t) else { return false }
        return h.gustKmh >= windyGustKmh
    }
    func ideal(_ t: Date, _ e: Exposure) -> Bool {
        guard usable(t, e) else { return false }
        let sunOK: Bool = switch e {
        case .shade, .partly, .underRoof, .noSun: true
        case .sun: roof
        case .unknown: false
        }
        return sunOK && wet(t) == nil && !gusts(t)
    }

    var best: Range<Int>?
    var runStart: Int?
    for i in 0...profile.count {
        let ok = i < profile.count && ideal(profile[i].0, profile[i].1)
        if ok, runStart == nil { runStart = i }
        if !ok, let s = runStart {
            if i - s >= 2, best == nil || (i - s) > best!.count { best = s..<i }
            runStart = nil
        }
    }
    if best == nil {
        // no ideal stretch: the best hour that is left (or half hour, where less is left in one piece)
        func score(_ i: Int) -> Double {
            let (t, e) = profile[i]
            var v: Double = switch e {
            case .shade, .underRoof: 3
            case .partly, .noSun: 2
            case .unknown: 1
            case .sun: roof ? 3 : 0
            }
            if gusts(t) { v -= 4 }
            if let chance = wet(t) { v -= 10 + 10 * chance }
            return v
        }
        let ok = profile.indices.map { usable(profile[$0].0, profile[$0].1) }
        for length in [4, 3, 2] where best == nil {
            var top: Double = -.infinity
            for s in 0...max(0, profile.count - length) where s + length <= profile.count {
                guard ok[s..<(s + length)].allSatisfy({ $0 }) else { continue }
                let total = (s..<(s + length)).reduce(0) { $0 + score($1) }
                if total > top { top = total; best = s..<(s + length) }
            }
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
                    temperatureC: temp, windWord: word, rainChance: slice.compactMap { wet($0.0) }.max(),
                    gusty: slice.contains { gusts($0.0) })
}
