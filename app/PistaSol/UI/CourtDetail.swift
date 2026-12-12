import PistaSolKit
import SwiftUI

/// The court's whole day: the best time to play, the hours, the wind, the sun and the air.
struct CourtDay: View {
    @Bindable var model: AppModel
    let court: Court
    /// On a page of its own it carries the weather's mark; under the court's the mark is there already.
    var showsMark = true

    var body: some View {
        let place = model.weatherPlace(for: court)
        let weather: ForecastDay? = {
            if case .loaded(let d?)? = model.weatherStore.state(place: place, day: model.date, timeZone: model.timeZone) { return d }
            return nil
        }()
        let club = model.club(for: court)
        VStack(alignment: .leading, spacing: 12) {
            // a best time is always shown: the shown day's, or the next day's once the shown one has none left
            if let best = best(weather: weather, club: club) {
                Label(bestText(best, tomorrow: false), systemImage: "sparkles")
                    .font(StyleE.serif(13, bold: true)).foregroundStyle(Color(StyleE.ink))
            } else if let best = nextDayBest(place: place, club: club) {
                Label(bestText(best, tomorrow: true), systemImage: "sparkles")
                    .font(StyleE.serif(13, bold: true)).foregroundStyle(Color(StyleE.ink))
            }
            HourlyStrip(model: model, court: court, weather: weather)
            WeatherRow(court: court, state: model.weatherStore.state(place: place, day: model.date, timeZone: model.timeZone),
                       date: model.date, attribution: model.weatherStore.attribution,
                       openMeteo: model.weatherStore.isOpenMeteo(place: place, day: model.date, timeZone: model.timeZone),
                       detailed: true, showsMark: showsMark)
            Text(sunTimes(court)).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
            if let air = airLine(model.weatherStore.airQuality(place: place, day: model.date, timeZone: model.timeZone)) {
                Label(air, systemImage: "aqi.medium").font(StyleE.serif(12))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color(StyleE.sheetText))
        // the next day's forecast, for when the best time moves to it
        .task(id: "\(place)|\(nextDay.timeIntervalSince1970)") {
            model.weatherStore.load(place: place, at: court.center, day: nextDay, timeZone: model.timeZone)
        }
    }

    private var nextDay: Date {
        let day = localDayRange(containing: model.date, timeZone: model.timeZone).start
        return localDayRange(containing: day.addingTimeInterval(36 * 3600), timeZone: model.timeZone).start
    }

    private func nextDayBest(place: String, club: Club?) -> BestTime? {
        // only today moves on to tomorrow; another day with no time to play (the club closed) just has none
        let shown = localDayRange(containing: model.date, timeZone: model.timeZone).start
        guard shown == localDayRange(containing: .now, timeZone: model.timeZone).start,
              let profile = model.nextDayProfile else { return nil }
        let weather: ForecastDay? = {
            if case .loaded(let d?)? = model.weatherStore.state(place: place, day: nextDay, timeZone: model.timeZone) { return d }
            return nil
        }()
        return bestTime(court: court, profile: underSky(profile, weather), weather: weather, openingHours: club?.openingHours,
                        from: nextDay, timeZone: model.timeZone)
    }

    private func best(weather: ForecastDay?, club: Club?) -> BestTime? {
        guard let profile = model.selectedProfile else { return nil }
        let dayStart = localDayRange(containing: model.date, timeZone: model.timeZone).start
        // today is the city's, whatever the phone's time zone
        let from = dayStart == localDayRange(containing: .now, timeZone: model.timeZone).start ? Date.now : dayStart
        return bestTime(court: court, profile: profile, weather: weather, openingHours: club?.openingHours,
                        from: from, timeZone: model.timeZone)
    }

    private func sunTimes(_ court: Court) -> String {
        let t = PistaSolKit.sunTimes(on: model.date, lat: court.center.lat, lon: court.center.lon, timeZone: model.timeZone)
        var parts: [String] = []
        if let r = t.sunrise { let c = clockLabel(r, timeZone: model.timeZone); parts.append(String(localized: "Sunrise \(c)", bundle: .app)) }
        if let g = t.goldenHourStart { let c = clockLabel(g, timeZone: model.timeZone); parts.append(String(localized: "Golden hour \(c)", bundle: .app)) }
        if let s = t.sunset { let c = clockLabel(s, timeZone: model.timeZone); parts.append(String(localized: "Sunset \(c)", bundle: .app)) }
        return parts.joined(separator: " · ")
    }

    private func bestText(_ b: BestTime, tomorrow: Bool) -> String {
        var detail: [String] = []
        switch b.exposure {
        case .shade: detail.append(String(localized: "shade", bundle: .app))
        case .partly: detail.append(String(localized: "partly shaded", bundle: .app))
        case .underRoof: detail.append(String(localized: "under a roof", bundle: .app))
        case .sun: detail.append(String(localized: "sun", bundle: .app))
        case .noSun: detail.append(String(localized: "lit court", bundle: .app))
        case .unknown: break
        }
        if let chance = b.rainChance {
            let percent = Int((chance * 100).rounded())
            detail.append(String(localized: "rain \(percent)%", bundle: .app))
        }
        if let t = b.temperatureC { detail.append("\(Int(t.rounded()))°") }
        if b.gusty {
            detail.append(String(localized: "gusty wind", bundle: .app))
        } else if let w = b.windWord {
            detail.append(loc("\(w) wind"))
        }
        let from = clockLabel(b.start, timeZone: model.timeZone), to = clockLabel(b.end, timeZone: model.timeZone)
        let details = detail.joined(separator: ", ")
        return tomorrow ? String(localized: "Tomorrow's best time: \(from)–\(to) — \(details)", bundle: .app)
            : String(localized: "Best time: \(from)–\(to) — \(details)", bundle: .app)
    }

    private func airLine(_ rows: [AirQuality]) -> String? {
        guard let r = rows.last(where: { $0.date <= model.date }) ?? rows.first, let aqi = r.europeanAQI else { return nil }
        let word = loc(aqi < 20 ? "air good" : aqi < 40 ? "air fair" : aqi < 60 ? "air moderate" : aqi < 80 ? "air poor" : "air very poor")
        let pollen = [r.grassPollen, r.olivePollen, r.birchPollen].compactMap { $0 }.max() ?? 0
        let pWord = loc(pollen < 10 ? "pollen low" : pollen < 50 ? "pollen moderate" : "pollen high")
        return String(localized: "Air: \(word) (EAQI \(aqi)) · pollen \(pWord)", bundle: .app)
    }
}

/// The club: when it is open, where it is, what it has and what is around.
struct CourtClub: View {
    let model: AppModel
    let court: Court
    @Environment(\.locale) private var locale

    var body: some View {
        let club = model.club(for: court), amenities = model.amenities(for: court)
        VStack(alignment: .leading, spacing: 14) {
            if let hours = club?.openingHours {
                OpeningHoursSection(hours: hours, words: hoursWords(locale), at: model.date, timeZone: model.timeZone)
            }
            if let address = club?.address {
                Label(address, systemImage: "mappin.and.ellipse").font(StyleE.serif(12))
            }
            AmenitiesSection(amenities: amenities)
            if club?.openingHours == nil, club?.address == nil, amenities.isEmpty,
               club?.website == nil, club?.phone == nil, club?.playtomicURL == nil, club?.courtsTotal == nil {
                Text("Nothing is known about this club yet. You can add it with the wrench above.")
                    .font(StyleE.serif(13, italic: true)).foregroundStyle(Color(StyleE.secondaryText))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color(StyleE.sheetText))
    }
}

/// Day and month names in the app's language and the words around them: each starts with a capital, as the cells of
/// a table do ("Пн", "Свята", "Cerrado").
func hoursWords(_ locale: Locale) -> OpeningHoursWords {
    var cal = Calendar(identifier: .gregorian)
    cal.locale = locale
    let sundayFirst = cal.shortStandaloneWeekdaySymbols
    let days = Array(sundayFirst[1...]) + [sundayFirst[0]]
    func capital(_ s: String) -> String { s.prefix(1).uppercased(with: locale) + s.dropFirst() }
    return OpeningHoursWords(days: days.map(capital), months: cal.shortStandaloneMonthSymbols,
                             holidays: capital(String(localized: "holidays", bundle: .app)),
                             closed: capital(String(localized: "closed", bundle: .app)),
                             allDay: capital(String(localized: "open 24 hours", bundle: .app)))
}

/// The club's hours as a small table, days on the left and hours on the right, the shown day's row in bold, and
/// whether the club is open at the time on the slider.
private struct OpeningHoursSection: View {
    let hours: String
    let words: OpeningHoursWords
    let at: Date
    let timeZone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Opening hours").font(StyleE.serif(13, bold: true))
                if let status = openStatus(hours, at: at, timeZone: timeZone) { pill(status) }
            }
            if let rows = openingHoursRows(hours, words: words, on: at, timeZone: timeZone) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 3) {
                    ForEach(rows.indices, id: \.self) { i in
                        let row = rows[i]
                        GridRow {
                            Text(row.days ?? String(localized: "Every day", bundle: .app))
                            Text(row.times).monospacedDigit()
                        }
                        .font(StyleE.serif(12, bold: row.isToday))
                        .foregroundStyle(Color(row.isToday ? StyleE.sheetText : StyleE.secondaryText))
                    }
                }
            } else {
                Text(hours).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
            }
        }
    }

    private func pill(_ status: OpenStatus) -> some View {
        let open: Bool
        let text: String
        switch status {
        case .open(let until):
            open = true
            let t = clockLabel(until, timeZone: timeZone)
            text = String(localized: "Open until \(t)", bundle: .app)
        case .closed(let opensAt?):
            open = false
            let t = clockLabel(opensAt, timeZone: timeZone)
            text = String(localized: "Closed · opens at \(t)", bundle: .app)
        case .closed(nil):
            open = false
            text = String(localized: "Closed", bundle: .app)
        case .closedAllDay:
            open = false
            text = String(localized: "Closed all day", bundle: .app)
        }
        let colour = open ? Color(red: 0.29, green: 0.5, blue: 0.24) : Color(StyleE.accent)
        return Text(text).font(StyleE.serif(11, bold: true)).foregroundStyle(colour)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Capsule().fill(colour.opacity(0.12)))
    }
}
