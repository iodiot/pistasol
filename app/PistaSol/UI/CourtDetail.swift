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
            HourlyStrip(model: model, court: court, weather: weather)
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

    private func bestText(_ b: BestTime) -> String {
        var detail = [b.exposure == .shade ? "shade" : b.exposure == .partly ? "partly shaded"
                      : b.exposure == .underRoof ? "under a roof" : "lit court"]
        if let t = b.temperatureC { detail.append("\(Int(t.rounded()))°") }
        if let w = b.windWord { detail.append("\(w) wind") }
        return "Best time: \(clockLabel(b.start, timeZone: model.timeZone))–\(clockLabel(b.end, timeZone: model.timeZone)) — "
            + detail.joined(separator: ", ")
    }

    private func airLine(_ rows: [AirQuality]) -> String? {
        guard let r = rows.last(where: { $0.date <= model.date }) ?? rows.first, let aqi = r.europeanAQI else { return nil }
        let word = aqi < 20 ? "good" : aqi < 40 ? "fair" : aqi < 60 ? "moderate" : aqi < 80 ? "poor" : "very poor"
        let pollen = [r.grassPollen, r.olivePollen, r.birchPollen].compactMap { $0 }.max() ?? 0
        let pWord = pollen < 10 ? "low" : pollen < 50 ? "moderate" : "high"
        return "Air: \(word) (EAQI \(aqi)) · pollen \(pWord)"
    }
}
