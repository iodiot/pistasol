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
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 2) {
                    CourtDiagramView(diagram: model.selectedDiagram, exposure: state?.exposure, windRelativeDeg: windRelative)
                        .frame(width: 164, height: 96)
                    HStack(spacing: 10) {
                        HStack(spacing: 3) {
                            Circle().fill(Color(StyleE.courtSun)).overlay(Circle().stroke(Color(StyleE.ink), lineWidth: 1.5))
                                .frame(width: 9, height: 9)
                            Text("Sun")
                        }
                        if windRelative != nil {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.right").foregroundStyle(Color(StyleE.wind))
                                Text("Wind")
                            }
                        }
                    }
                    .font(StyleE.serif(10)).foregroundStyle(Color(StyleE.secondaryText))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(clockLabel(model.date, timeZone: model.timeZone)).font(StyleE.serif(24, bold: true))
                    Group {
                        if sun.isUp { Text("sun \(Int(sun.altitudeDeg.rounded()))° · \(compassName(sun.azimuthDeg))") }
                        else { Text("sun is down") }
                    }
                        .font(StyleE.serif(11)).foregroundStyle(Color(StyleE.secondaryText))
                    Text(exposureText(state?.exposure)).font(StyleE.serif(12))
                    if let end = state?.sunInEyes {
                        Text("\(end.rawValue): sun in eyes").font(StyleE.serif(12, bold: true)).foregroundStyle(Color(StyleE.accent))
                        if let until = state?.sunInEyesUntil {
                            Text("until \(clockLabel(until, timeZone: model.timeZone))").font(StyleE.serif(11))
                                .foregroundStyle(Color(StyleE.secondaryText))
                        }
                    }
                }
            }
            WeatherRow(court: court,
                       state: model.weatherStore.state(place: model.weatherPlace(for: court), day: model.date, timeZone: model.timeZone),
                       date: model.date, attribution: model.weatherStore.attribution)
            Text(sunTimesLine).font(StyleE.serif(11)).foregroundStyle(Color(StyleE.secondaryText))
            HStack(spacing: 8) {
                DirectionsMenu(lat: court.center.lat, lon: court.center.lon, name: model.club(for: court)?.name)
                if let site = club?.website, let url = URL(string: site) {
                    ActionButton(title: "Website", icon: "safari", url: url)
                }
                if let phone = club?.phone?.filter({ "+0123456789".contains($0) }), !phone.isEmpty, let url = URL(string: "tel:\(phone)") {
                    ActionButton(title: "Call", icon: "phone", url: url)
                }
                if let link = club?.playtomicURL, let url = URL(string: link) {
                    ActionButton(title: "Playtomic", icon: "calendar", url: url)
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

    private var sunTimesLine: String {
        let t = sunTimes(on: model.date, lat: court.center.lat, lon: court.center.lon, timeZone: model.timeZone)
        var parts: [String] = []
        if let r = t.sunrise { let c = clockLabel(r, timeZone: model.timeZone); parts.append(String(localized: "Sunrise \(c)")) }
        if let g = t.goldenHourStart { let c = clockLabel(g, timeZone: model.timeZone); parts.append(String(localized: "Golden hour \(c)")) }
        if let s = t.sunset { let c = clockLabel(s, timeZone: model.timeZone); parts.append(String(localized: "Sunset \(c)")) }
        return parts.joined(separator: " · ")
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
            Label(title, systemImage: icon).font(StyleE.serif(12, bold: true)).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Capsule().fill(Color(StyleE.land)))
        }
    }
}
