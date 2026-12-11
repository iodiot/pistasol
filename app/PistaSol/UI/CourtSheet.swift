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
                if let line = clubCourtsLine(club, onMap: model.courts.lazy.filter { $0.clubID == court.clubID }.count) {
                    Text(line).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
            Spacer()
            if showClose {
                Button { model.selectedCourtID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                        .padding(8).background(Circle().fill(Color(StyleE.land)))
                }
                .accessibilityLabel("Close")
            }
        }
        .foregroundStyle(Color(StyleE.sheetText))
    }
}

struct CourtSheet: View {
    @Bindable var model: AppModel
    let court: Court
    /// The header sits outside, pinned, when the card scrolls.
    var showHeader = true
    var diagramHeight: CGFloat = 170

    var body: some View {
        let state = model.courtStates[court.id]
        let club = model.club(for: court)
        let sun = sunPosition(at: model.date, lat: court.center.lat, lon: court.center.lon)
        VStack(alignment: .leading, spacing: 8) {
            if showHeader { CourtHeader(model: model, court: court) }
            // the court diagram is the main thing: full width, the sun circling around it
            CourtDiagramView(diagram: model.selectedDiagram, exposure: state?.exposure, windRelativeDeg: windRelative,
                             windKmh: currentHour?.windKmh, calmKmh: calmWind)
                .aspectRatio(2.0, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: diagramHeight)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(clockLabel(model.date, timeZone: model.timeZone)).font(StyleE.serif(24, bold: true))
                    Text(exposureText(state?.exposure)).font(StyleE.serif(15, bold: true))
                    if !sun.isUp {
                        Text("sun is down").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                    }
                }
                if let end = state?.sunInEyes {
                    HStack(spacing: 4) {
                        Image(systemName: "sun.max.fill").foregroundStyle(Color(StyleE.accent))
                        Text("\(end.rawValue): sun in eyes").font(StyleE.serif(13, bold: true)).foregroundStyle(Color(StyleE.accent))
                        if let until = state?.sunInEyesUntil {
                            Text("until \(clockLabel(until, timeZone: model.timeZone))").font(StyleE.serif(12))
                                .foregroundStyle(Color(StyleE.secondaryText))
                        }
                    }
                }
            }
            WeatherRow(court: court,
                       state: model.weatherStore.state(place: model.weatherPlace(for: court), day: model.date, timeZone: model.timeZone),
                       date: model.date, attribution: model.weatherStore.attribution,
                       openMeteo: model.weatherStore.isOpenMeteo(place: model.weatherPlace(for: court), day: model.date, timeZone: model.timeZone))
            AmenityIconsRow(amenities: model.amenities(for: court))
            HStack(spacing: 8) {
                DirectionsMenu(lat: court.center.lat, lon: court.center.lon, name: model.club(for: court)?.name)
                if let site = club?.website, let url = URL(string: site) {
                    ActionButton(title: "Website", icon: "globe", url: url)
                }
                if let phone = club?.phone?.filter({ "+0123456789".contains($0) }), !phone.isEmpty, let url = URL(string: "tel:\(phone)") {
                    ActionButton(title: "Call", icon: "phone.fill", url: url)
                }
                if let link = club?.playtomicURL, let url = URL(string: link) {
                    ActionButton(title: "Playtomic", icon: "calendar.badge.plus", url: url)
                }
            }
        }
        .foregroundStyle(Color(StyleE.sheetText))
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

    private func exposureText(_ e: Exposure?) -> LocalizedStringKey {
        switch e {
        case .sun: "In the sun"
        case .partly: "Partly in shade"
        case .shade: "In the shade"
        case .noSun: "No sun"
        case .underRoof: "Under a roof"
        default: "Orientation unknown"
        }
    }

}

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
                .font(StyleE.serif(12, bold: true)).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Capsule().fill(Color(StyleE.land)))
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
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color(StyleE.ink)))
        }
        .accessibilityLabel(Text(title))
    }
}
