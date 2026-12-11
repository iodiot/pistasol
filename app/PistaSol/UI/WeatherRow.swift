import PistaSolKit
import SwiftUI
import WeatherKit

/// Weather for the chosen hour, play warnings and wind relative to the court.
struct WeatherRow: View {
    let court: Court
    let state: WeatherStore.State?
    let date: Date
    let attribution: WeatherAttribution?
    var openMeteo = false
    /// The expanded card shows feels-like, gusts, how the wind crosses the court and every warning.
    var detailed = false

    var body: some View {
        switch state {
        case .loading?:
            if !detailed { Text("Loading weather…").font(StyleE.serif(12, italic: true)).foregroundStyle(Color(StyleE.secondaryText)) }
        case .failed?:
            if detailed { EmptyView() } else {
            Text("Weather unavailable").font(StyleE.serif(12, italic: true)).foregroundStyle(Color(StyleE.secondaryText))
            }
        case .loaded(let day?)?:
            if let h = day.hour(at: date) {
                loaded(day: day, hour: h)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func loaded(day: ForecastDay, hour h: HourlyWeather) -> some View {
        let warnings = playWarnings(court: court, weather: day, at: date)
        if detailed {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(Int(h.temperatureC.rounded()))° · feels \(Int(h.feelsLikeC.rounded()))° · wind \(Int(h.windKmh.rounded())) km/h, gusts \(Int(h.gustKmh.rounded()))")
                    .font(StyleE.serif(12))
                if let text = windLine(h) {
                    Label { Text(text).font(StyleE.serif(12, italic: true)) } icon: {
                        Image(systemName: "wind").foregroundStyle(Color(StyleE.wind(kmh: h.windKmh)))
                    }
                }
                // the first warning is already on the card above
                if warnings.count > 1 { WarningChips(warnings: Array(warnings.dropFirst())) }
            }
        } else {
            // one line when it fits; in longer languages the warning moves under it instead of being cut off
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    basics(h)
                    if let w = warnings.first { WarningChips(warnings: [w]).fixedSize() }
                    Spacer(minLength: 4)
                    attributionMark
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 14) {
                        basics(h)
                        Spacer(minLength: 4)
                        attributionMark
                    }
                    if let w = warnings.first { WarningChips(warnings: [w]) }
                }
            }
            .font(StyleE.serif(13))
            .lineLimit(1)
            .labelStyle(.titleAndIcon)
        }
    }

    @ViewBuilder
    private func basics(_ h: HourlyWeather) -> some View {
        Label { Text(tempText(h)) } icon: { Image(systemName: h.symbol).symbolRenderingMode(.multicolor) }
            .fixedSize()
        if h.rainChance >= 0.1 {
            Label("\(Int((h.rainChance * 100).rounded()))%", systemImage: "drop.fill").fixedSize()
        }
    }

    /// Temperature, with "feels" only when it differs noticeably.
    private func tempText(_ h: HourlyWeather) -> LocalizedStringKey {
        let t = Int(h.temperatureC.rounded()), f = Int(h.feelsLikeC.rounded())
        return abs(t - f) >= 3 ? "\(t)°, feels \(f)°" : "\(t)°"
    }

    /// Apple Weather mark, required wherever WeatherKit data is shown; tapping it opens the legal page.
    @ViewBuilder
    private var attributionMark: some View {
        if openMeteo {
            Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                .font(.system(size: 10)).foregroundStyle(Color(StyleE.secondaryText)).fixedSize()
        } else if let attribution {
            Link(destination: attribution.legalPageURL) {
                AsyncImage(url: attribution.combinedMarkLightURL) { image in
                    image.resizable().scaledToFit()
                } placeholder: { Text(" Weather").font(.system(size: 8)) }
                .frame(height: 9)
                .opacity(0.7)
            }
            .accessibilityLabel(Text("Apple Weather, legal information"))
            .fixedSize()
        } else {
            // the mark has not come yet, or could not be had
            Link(destination: URL(string: "https://weatherkit.apple.com/legal-attribution.html")!) {
                Text(verbatim: "\u{F8FF} Weather").font(.system(size: 10)).foregroundStyle(Color(StyleE.secondaryText))
            }
            .accessibilityLabel(Text("Apple Weather, legal information"))
            .fixedSize()
        }
    }

    private func windLine(_ h: HourlyWeather) -> LocalizedStringKey? {
        courtWind(court: court, weather: h).flatMap(windText)
    }

    private func windText(_ wind: CourtWind) -> LocalizedStringKey? {
        switch wind {
        case .calm: return nil
        case .along(let end, _):
            let from = end.rawValue, other = end == .a ? "B" : "A"
            return "Wind along the court from \(from): lobs from \(from) drift long, from \(other) fall short"
        case .across: return "Crosswind: lobs drift sideways"
        case .diagonal(let end, _):
            let from = end.rawValue
            return "Wind at an angle from the \(from) end"
        }
    }
}

struct WarningChips: View {
    let warnings: [PlayWarning]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(warnings.enumerated()), id: \.offset) { _, w in
                    Label(text(w), systemImage: icon(w))
                        .font(StyleE.serif(11, bold: true))
                        .foregroundStyle(Color(StyleE.sheetText))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Capsule().fill(Color(UIColor(hex: 0xFFE7A3))))
                }
            }
        }
    }

    private func text(_ w: PlayWarning) -> LocalizedStringKey {
        switch w {
        case .windy(let g): "Gusts \(g) km/h"
        case .rainLikely(let p): "Rain likely (\(p)%)"
        case .wetCourt(let h): "Rained \(h) h ago — court may be wet"
        case .highUV(let uv): "UV \(uv): sunscreen"
        case .heat(let t): "Hot: \(t)°"
        }
    }

    private func icon(_ w: PlayWarning) -> String {
        switch w {
        case .windy: "wind"
        case .rainLikely: "cloud.rain"
        case .wetCourt: "drop.triangle"
        case .highUV: "sun.max.trianglebadge.exclamationmark"
        case .heat: "thermometer.sun"
        }
    }
}
