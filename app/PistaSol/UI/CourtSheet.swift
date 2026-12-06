import PistaSolKit
import SwiftUI

struct CourtSheet: View {
    @Bindable var model: AppModel
    let court: Court

    var body: some View {
        let state = model.courtStates[court.id]
        let club = model.club(for: court)
        let sun = sunPosition(at: model.date, lat: court.center.lat, lon: court.center.lon)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(club?.name ?? String(localized: "Padel court")).font(StyleE.serif(18, bold: true)).lineLimit(1)
                    Text(factsLine(court)).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
                Spacer()
                Button { model.selectedCourtID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                        .padding(8).background(Circle().fill(Color(StyleE.land)))
                }
                .accessibilityLabel("Close")
            }
            // the court diagram is the main thing: full width, the sun circling around it
            CourtDiagramView(diagram: model.selectedDiagram, exposure: state?.exposure, windRelativeDeg: windRelative)
                .aspectRatio(2.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(clockLabel(model.date, timeZone: model.timeZone)).font(StyleE.serif(26, bold: true))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(exposureText(state?.exposure)).font(StyleE.serif(13, bold: true))
                        Group {
                            if sun.isUp { Text("sun \(Int(sun.altitudeDeg.rounded()))° · \(compassName(sun.azimuthDeg))") }
                            else { Text("sun is down") }
                        }
                        .font(StyleE.serif(11)).foregroundStyle(Color(StyleE.secondaryText))
                    }
                    if let end = state?.sunInEyes {
                        HStack(spacing: 4) {
                            Text("\(end.rawValue): sun in eyes").font(StyleE.serif(12, bold: true)).foregroundStyle(Color(StyleE.accent))
                            if let until = state?.sunInEyesUntil {
                                Text("until \(clockLabel(until, timeZone: model.timeZone))").font(StyleE.serif(11))
                                    .foregroundStyle(Color(StyleE.secondaryText))
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                DiagramLegend(showWind: windRelative != nil)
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

    /// Direction the wind blows towards, relative to the court axis A→B (for the arrow on the diagram).
    private var windRelative: Double? {
        guard case .loaded(let day?)? = model.weatherStore.state(place: model.weatherPlace(for: court), day: model.date, timeZone: model.timeZone),
              let h = day.hour(at: model.date), h.windKmh >= calmWindKmh, let bearing = court.bearingDeg,
              court.hasReliableOrientation, !court.isUnderRoof else { return nil }
        return h.windFromDeg + 180 - bearing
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

/// Sun dot and wind arrow key for the diagram.
private struct DiagramLegend: View {
    let showWind: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle().fill(Color(StyleE.courtSun)).overlay(Circle().stroke(Color(StyleE.ink), lineWidth: 1.5))
                    .frame(width: 9, height: 9)
                Text("Sun")
            }
            if showWind {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.right").foregroundStyle(Color(StyleE.wind))
                    Text("Wind")
                }
            }
        }
        .font(StyleE.serif(10)).foregroundStyle(Color(StyleE.secondaryText))
    }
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
