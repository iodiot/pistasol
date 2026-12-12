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
    /// The day's page shows feels-like, gusts, how the wind crosses the court and every warning.
    var detailed = false
    /// The mark of where the weather is from: on every page that shows it.
    var showsMark = true

    var body: some View {
        switch state {
        case .loading?:
            if !detailed {
                Text("Loading weather…").font(StyleE.serif(12, italic: true)).foregroundStyle(Color(StyleE.secondaryText)).frame(height: Self.height)
            }
        case .failed?:
            if detailed { EmptyView() } else {
            Text("Weather unavailable").font(StyleE.serif(12, italic: true)).foregroundStyle(Color(StyleE.secondaryText)).frame(height: Self.height)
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
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(Int(h.temperatureC.rounded()))° · feels \(Int(h.feelsLikeC.rounded()))° · wind \(Int(h.windKmh.rounded())) km/h, gusts \(Int(h.gustKmh.rounded()))")
                        .font(StyleE.serif(12))
                    if showsMark {
                        Spacer(minLength: 0)
                        attributionMark
                    }
                }
                if let text = windLine(h) {
                    Label { Text(text).font(StyleE.serif(12, italic: true)) } icon: {
                        Image(systemName: "wind").foregroundStyle(Color(StyleE.wind(kmh: h.windKmh)))
                    }
                }
                // beside the court (the iPhone Duo's side panel) the first warning is already there
                let rest = showsMark ? warnings : Array(warnings.dropFirst())
                if !rest.isEmpty { WarningChips(warnings: rest) }
            }
        } else {
            // always one line, as tall with a warning as without: the card keeps still while the time slider is moved.
            // For a long warning, in some languages, the lesser things make room; one that is longer still is pushed along
            let whole = warnings.first.map { AnyView(WarningChips(warnings: [$0]).fixedSize()) }
            ViewThatFits(in: .horizontal) {
                line(h, warning: whole)
                line(h, feels: false, warning: whole)
                line(h, feels: false, rain: false, warning: whole)
                line(h, feels: false, rain: false, warning: warnings.first.map { AnyView(WarningChips(warnings: [$0])) })
            }
            .frame(height: Self.height)
            .font(StyleE.serif(13))
            .lineLimit(1)
            .labelStyle(.titleAndIcon)
        }
    }

    private static let height: CGFloat = 25

    private func line(_ h: HourlyWeather, feels: Bool = true, rain: Bool = true, warning: AnyView?) -> some View {
        HStack(spacing: 14) {
            basics(h, feels: feels, rain: rain)
            if let warning { warning }
            Spacer(minLength: 4)
            attributionMark
        }
    }

    @ViewBuilder
    private func basics(_ h: HourlyWeather, feels: Bool, rain: Bool) -> some View {
        Label { Text(feels ? tempText(h) : "\(Int(h.temperatureC.rounded()))°") } icon: { Image(systemName: h.symbol).symbolRenderingMode(.multicolor) }
            .fixedSize()
        if rain, h.rainChance >= 0.1 {
            Label("\(Int((h.rainChance * 100).rounded()))%", systemImage: "drop.fill").fixedSize()
        }
    }

    /// Temperature, with "feels" only when it differs noticeably.
    private func tempText(_ h: HourlyWeather) -> LocalizedStringKey {
        let t = Int(h.temperatureC.rounded()), f = Int(h.feelsLikeC.rounded())
        return abs(t - f) >= 3 ? "\(t)°, feels \(f)°" : "\(t)°"
    }

    private var attributionMark: some View { WeatherMark(attribution: attribution, openMeteo: openMeteo) }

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
        case .snowLikely(let p): "Snow likely (\(p)%)"
        case .wetCourt(let h): "Rained \(h) h ago — court may be wet"
        case .highUV(let uv): "UV \(uv): sunscreen"
        case .heat(let t): "Hot: \(t)°"
        }
    }

    private func icon(_ w: PlayWarning) -> String {
        switch w {
        case .windy: "wind"
        case .rainLikely: "cloud.rain"
        case .snowLikely: "cloud.snow"
        case .wetCourt: "drop.triangle"
        case .highUV: "sun.max.trianglebadge.exclamationmark"
        case .heat: "thermometer.sun"
        }
    }
}

/// Apple Weather mark, required wherever WeatherKit data is shown; tapping it opens the legal page.
struct WeatherMark: View {
    let attribution: WeatherAttribution?
    var openMeteo = false

    var body: some View {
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
}

/// The city's weather at the time on the slider, over it: why the courts are in the sun, or none of them is.
struct CityWeather: View {
    let model: AppModel

    /// The line keeps its place while the forecast is on its way, so that the bar does not grow when it comes.
    private var isExpected: Bool {
        switch model.weatherStore.state(place: AppModel.cityPlace, day: model.date, timeZone: model.timeZone) {
        case nil, .loading: true
        case .loaded(let day): day != nil
        case .failed: false
        }
    }

    var body: some View {
        if isExpected {
            let h = model.forecast?.hour(at: model.date)
            HStack(spacing: 8) {
                if let h {
                    Image(systemName: h.symbol).symbolRenderingMode(.multicolor).frame(width: 20)
                    Text(verbatim: "\(Int(h.temperatureC.rounded()))°")
                    if h.sky.hidesSun { Text(h.sky.name) }
                }
                Spacer(minLength: 4)
                if model.forecast != nil {
                    WeatherMark(attribution: model.weatherStore.attribution,
                                openMeteo: model.weatherStore.isOpenMeteo(place: AppModel.cityPlace, day: model.date, timeZone: model.timeZone))
                }
            }
            .font(StyleE.serif(13)).lineLimit(1)
            .foregroundStyle(Color(StyleE.sheetText))
            .frame(height: 20)
        }
    }
}
