import PistaSolKit
import SwiftUI

/// The part of the card shown when it is pulled up.
struct CourtDetail: View {
    @Bindable var model: AppModel
    let court: Court

    var body: some View {
        let place = model.weatherPlace(for: court)
        let weather: ForecastDay? = {
            if case .loaded(let d?)? = model.weatherStore.state(place: place, day: model.date, timeZone: model.timeZone) { return d }
            return nil
        }()
        let club = model.club(for: court)
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            if let best = best(weather: weather, club: club) {
                Label(bestText(best), systemImage: "sparkles")
                    .font(StyleE.serif(13, bold: true)).foregroundStyle(Color(StyleE.ink))
            }
            WeatherRow(court: court, state: model.weatherStore.state(place: place, day: model.date, timeZone: model.timeZone),
                       date: model.date, attribution: nil, detailed: true)
            HourlyStrip(model: model, court: court, weather: weather)
            Text(sunTimes(court)).font(StyleE.serif(11)).foregroundStyle(Color(StyleE.secondaryText))
            if let air = airLine(model.weatherStore.airQuality(place: place, day: model.date, timeZone: model.timeZone)) {
                Label(air, systemImage: "aqi.medium").font(StyleE.serif(12))
            }
            AmenitiesSection(amenities: model.amenities(for: court))
            if let hours = club?.openingHours {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Opening hours").font(StyleE.serif(13, bold: true))
                    Text(hours).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
            if let address = club?.address {
                Label(address, systemImage: "mappin.and.ellipse").font(StyleE.serif(12))
            }
        }
        .foregroundStyle(Color(StyleE.sheetText))
    }

    private func best(weather: ForecastDay?, club: Club?) -> BestTime? {
        guard let profile = model.selectedProfile else { return nil }
        let dayStart = localDayRange(containing: model.date, timeZone: model.timeZone).start
        let from = Calendar.current.isDate(dayStart, equalTo: .now, toGranularity: .day) ? Date.now : dayStart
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

    private func bestText(_ b: BestTime) -> String {
        var detail = [b.exposure == .shade ? String(localized: "shade", bundle: .app) : b.exposure == .partly ? String(localized: "partly shaded", bundle: .app)
                      : b.exposure == .underRoof ? String(localized: "under a roof", bundle: .app) : String(localized: "lit court", bundle: .app)]
        if let t = b.temperatureC { detail.append("\(Int(t.rounded()))°") }
        if let w = b.windWord { detail.append(loc("\(w) wind")) }
        let from = clockLabel(b.start, timeZone: model.timeZone), to = clockLabel(b.end, timeZone: model.timeZone)
        let details = detail.joined(separator: ", ")
        return String(localized: "Best time: \(from)–\(to) — \(details)", bundle: .app)
    }

    private func airLine(_ rows: [AirQuality]) -> String? {
        guard let r = rows.last(where: { $0.date <= model.date }) ?? rows.first, let aqi = r.europeanAQI else { return nil }
        let word = loc(aqi < 20 ? "air good" : aqi < 40 ? "air fair" : aqi < 60 ? "air moderate" : aqi < 80 ? "air poor" : "air very poor")
        let pollen = [r.grassPollen, r.olivePollen, r.birchPollen].compactMap { $0 }.max() ?? 0
        let pWord = loc(pollen < 10 ? "pollen low" : pollen < 50 ? "pollen moderate" : "pollen high")
        return String(localized: "Air: \(word) (EAQI \(aqi)) · pollen \(pWord)", bundle: .app)
    }
}
