import PistaSolKit
import SwiftUI

/// The card's top: the club, the court's facts and the close button. An open card keeps it in place while the
/// rest scrolls under it.
struct CourtHeader: View {
    @Bindable var model: AppModel
    let court: Court
    /// On a closed iPhone Duo the button is in the vertical bar instead.
    var showClose = true

    var body: some View {
        let club = model.club(for: court)
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(club?.name ?? String(localized: "Padel court", bundle: .app)).font(StyleE.serif(18, bold: true)).lineLimit(1)
                Text(numberedFactsLine(court)).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                    .lineLimit(1).minimumScaleFactor(0.8)
                if let line = clubCourtsLine(club, onMap: model.courts.lazy.filter { $0.clubID == court.clubID }.count) {
                    Text(line).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
            Spacer(minLength: 0)
            Button { model.fixing = true } label: { icon("wrench.adjustable.fill") }.accessibilityLabel("Fix a mistake")
            if showClose {
                Button { model.selectedCourtID = nil } label: { icon("xmark") }.accessibilityLabel("Close")
            }
        }
        .foregroundStyle(Color(StyleE.sheetText))
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 13, weight: .bold))
            .frame(width: 32, height: 32).background(Circle().fill(Color(StyleE.land)))
            .contentShape(Circle().inset(by: -4))
    }
}

struct CourtSheet: View {
    @Bindable var model: AppModel
    let court: Court
    /// The header sits outside, pinned, when the card scrolls.
    var showHeader = true
    /// The closed iPhone Duo: its screen is wide and short, so the court lies beside the time instead of over it and
    /// the icons share one line, and the map keeps the height this saves.
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showHeader { CourtHeader(model: model, court: court) }
            if compact {
                HStack(spacing: 16) {
                    diagram.frame(width: 216, height: 108)
                    moment
                    Spacer(minLength: 0)
                }
            } else {
                // the court diagram is the main thing: full width, the sun circling around it
                diagram.frame(maxWidth: .infinity, maxHeight: 170)
                moment
            }
            WeatherRow(court: court,
                       state: model.weatherStore.state(place: model.weatherPlace(for: court), day: model.date, timeZone: model.timeZone),
                       date: model.date, attribution: model.weatherStore.attribution,
                       openMeteo: model.weatherStore.isOpenMeteo(place: model.weatherPlace(for: court), day: model.date, timeZone: model.timeZone))
            AmenityIconsRow(amenities: model.amenities(for: court), oneLine: compact)
            links
        }
        .foregroundStyle(Color(StyleE.sheetText))
    }

    private var diagram: some View {
        CourtDiagramView(diagram: model.selectedDiagram, exposure: model.courtStates[court.id]?.exposure,
                         windRelativeDeg: windRelative, windKmh: currentHour?.windKmh, calmKmh: calmWind)
            .aspectRatio(2.0, contentMode: .fit)
    }

    /// The time on the slider and what the sun does to the court then.
    private var moment: some View {
        let state = model.courtStates[court.id]
        let sun = sunPosition(at: model.date, lat: court.center.lat, lon: court.center.lon)
        let line = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                           : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return VStack(alignment: .leading, spacing: 2) {
            line {
                Text(clockLabel(model.date, timeZone: model.timeZone)).font(StyleE.serif(24, bold: true))
                // nothing, while a city's shade is still being worked out
                (state.map { Text(exposureText($0.exposure)) } ?? Text(verbatim: " ")).font(StyleE.serif(15, bold: true))
                if !sun.isUp {
                    Text("sun is down").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
            if let end = state?.sunInEyes {
                let eyes = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(spacing: 4))
                eyes {
                    HStack(spacing: 4) {
                        Image(systemName: "sun.max.fill").foregroundStyle(Color(StyleE.accent))
                        Text("\(end.rawValue): sun in eyes").font(StyleE.serif(13, bold: true)).foregroundStyle(Color(StyleE.accent))
                    }
                    if let until = state?.sunInEyesUntil {
                        Text("until \(clockLabel(until, timeZone: model.timeZone))").font(StyleE.serif(12))
                            .foregroundStyle(Color(StyleE.secondaryText))
                    }
                }
            }
        }
    }

    private var links: some View {
        let club = model.club(for: court)
        return HStack(spacing: 8) {
            DirectionsMenu(lat: court.center.lat, lon: court.center.lon, name: club?.name)
            if let site = club?.website, let url = URL(string: site) {
                ActionButton(title: "Website", icon: "globe", url: url)
            }
            if let phone = club?.phone.flatMap(callablePhone), let url = URL(string: "tel:\(phone)") {
                ActionButton(title: "Call", icon: "phone.fill", url: url)
            }
            if let link = club?.playtomicURL, let url = URL(string: link) {
                ActionButton(title: "Playtomic", icon: "calendar.badge.plus", url: url)
            }
        }
    }

    private var currentHour: HourlyWeather? {
        guard case .loaded(let day?)? = model.weatherStore.state(place: model.weatherPlace(for: court), day: model.date,
                                                                 timeZone: model.timeZone) else { return nil }
        return day.hour(at: model.date)
    }

    /// Direction the wind blows towards, relative to the court axis A→B (for the arrow on the diagram).
    private var windRelative: Double? {
        guard case .loaded(let day?)? = model.weatherStore.state(place: model.weatherPlace(for: court), day: model.date, timeZone: model.timeZone),
              let h = day.hour(at: model.date), h.windKmh >= calmWindKmh, let bearing = court.bearingDeg,
              court.hasReliableOrientation, !court.isUnderRoof else { return nil }
        return h.windFromDeg + 180 - bearing
    }

    /// The wind when it is too light for an arrow, on an open court whose orientation is known.
    private var calmWind: Double? {
        guard let h = currentHour, h.windKmh < calmWindKmh, court.hasReliableOrientation, !court.isUnderRoof else { return nil }
        return h.windKmh
    }

    private func exposureText(_ e: Exposure) -> LocalizedStringKey {
        switch e {
        case .sun: "In the sun"
        case .partly: "Partly in shade"
        case .shade: "In the shade"
        case .noSun: "No sun"
        case .underRoof: "Under a roof"
        case .unknown: "Orientation unknown"
        }
    }

}

/// How tall the buttons at the bottom of the card are.
private let actionSize: CGFloat = 36

/// Directions in Apple Maps or Google Maps (the app if installed, otherwise the website).
private struct DirectionsMenu: View {
    let lat: Double
    let lon: Double
    let name: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Menu {
            Button { open("maps://?daddr=\(lat),\(lon)") } label: { Label("Apple Maps", systemImage: "map") }
            Button {
                let web = "https://www.google.com/maps/dir/?api=1&destination=\(lat),\(lon)"
                if let app = URL(string: "comgooglemaps://?daddr=\(lat),\(lon)&directionsmode=transit") {
                    openURL(app) { accepted in if !accepted { open(web) } }
                }
            } label: { Label("Google Maps", systemImage: "globe") }
        } label: {
            Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                .font(StyleE.serif(13, bold: true)).lineLimit(1)
                .padding(.horizontal, 13).padding(.vertical, 4)
                .frame(minHeight: actionSize)
                .background(Capsule(style: .circular).fill(Color(StyleE.land)))
        }
    }

    private func open(_ s: String) { if let u = URL(string: s) { openURL(u) } }
}

private struct ActionButton: View {
    let title: LocalizedStringKey
    let icon: String
    let url: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { openURL(url) } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(StyleE.sheet))
                .frame(width: actionSize, height: actionSize)
                .background(Circle().fill(Color(StyleE.ink)))
        }
        .accessibilityLabel(Text(title))
    }
}
