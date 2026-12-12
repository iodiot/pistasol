import PistaSolKit
import SwiftUI

/// The card's top: the club, the court's facts and the close button. It stays in place while the
/// rest is leafed through under it.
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
    /// What is at the club and around; with tabs that is on the club's own.
    var showIcons = true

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
            if showIcons { AmenityIconsRow(amenities: model.amenities(for: court), oneLine: compact) }
            links
        }
        .foregroundStyle(Color(StyleE.sheetText))
    }

    private var diagram: some View {
        CourtDiagramView(diagram: model.selectedDiagram, exposure: model.courtStates[court.id]?.exposure,
                         day: model.selectedDay, bearing: court.bearingDeg ?? 0, sky: model.sky, windRelativeDeg: windRelative, windKmh: currentHour?.windKmh, calmKmh: calmWind)
            .aspectRatio(2.0, contentMode: .fit)
    }

    /// The time on the slider and what the sun does to the court then.
    private var moment: some View {
        let state = model.courtStates[court.id]
        let line = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                           : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return VStack(alignment: .leading, spacing: 2) {
            line {
                Text(clockLabel(model.date, timeZone: model.timeZone)).font(StyleE.serif(24, bold: true))
                // nothing, while a city's shade is still being worked out
                (state.map { Text($0.exposure == .shade && model.sky.hidesSun ? model.sky.name : exposureText($0.exposure)) } ?? Text(verbatim: " ")).font(StyleE.serif(15, bold: true))
            }
            note(state)
        }
    }

    /// What the sun does next, or what there is to know with none: a line that is always there and always as tall, so
    /// that the card keeps still while the time slider is moved.
    private func note(_ state: CourtSunState?) -> some View {
        let note = state.map {
            sunNote(at: model.date, exposure: $0.exposure, eyes: $0.sunInEyes, eyesUntil: $0.sunInEyesUntil,
                    profile: model.selectedProfile ?? [], times: model.selectedTimes, lit: court.lit,
                    sky: { [day = model.forecast] in day?.hour(at: $0)?.sky ?? .open })
        } ?? .nothing
        let (icon, text) = words(note)
        let isWarning = if case .eyes = note { true } else { false }
        // beside the court there is little width, but room for another line
        let lines = compact ? 2 : 1
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).frame(width: 18)
                .foregroundStyle(Color(isWarning ? StyleE.accent : StyleE.secondaryText))
                .opacity(text.isEmpty ? 0 : 1)
            Text(verbatim: text).font(StyleE.serif(13, bold: isWarning)).lineLimit(lines).minimumScaleFactor(0.7)
                .foregroundStyle(Color(isWarning ? StyleE.accent : StyleE.sheetText))
        }
        .frame(height: 4 + 16 * CGFloat(lines), alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func words(_ note: SunNote) -> (icon: String, text: String) {
        func clock(_ d: Date) -> String { clockLabel(d, timeZone: model.timeZone) }
        switch note {
        case .eyes(let end, let until):
            let who = end.rawValue
            guard let until else { return ("sun.max.fill", String(localized: "\(who): sun in eyes", bundle: .app)) }
            let t = clock(until)
            return ("sun.max.fill", String(localized: "\(who): sun in eyes until \(t)", bundle: .app))
        case .skyFrom(let sky, let d):
            let t = clock(d)
            let text = switch sky {
            case .rain: String(localized: "Rain from \(t)", bundle: .app)
            case .snow: String(localized: "Snow from \(t)", bundle: .app)
            case .storm: String(localized: "Thunderstorm from \(t)", bundle: .app)
            case .fog: String(localized: "Fog from \(t)", bundle: .app)
            case .cloud, .open: String(localized: "Overcast from \(t)", bundle: .app)
            }
            return (SunMark.symbol(sky), text)
        case .shadeFrom(let d): let t = clock(d); return ("circle.lefthalf.filled", String(localized: "Shade from \(t)", bundle: .app))
        case .sunUntilSunset(let d): let t = clock(d); return ("sunset.fill", String(localized: "Sun until sunset at \(t)", bundle: .app))
        case .allShadeFrom(let d): let t = clock(d); return ("circle.lefthalf.filled", String(localized: "All in the shade from \(t)", bundle: .app))
        case .allSunFrom(let d): let t = clock(d); return ("sun.max", String(localized: "All in the sun from \(t)", bundle: .app))
        case .sunFrom(let d): let t = clock(d); return ("sun.max", String(localized: "Sun from \(t)", bundle: .app))
        case .noMoreSun:
            let isToday = localDayRange(containing: model.date, timeZone: model.timeZone).start
                == localDayRange(containing: .now, timeZone: model.timeZone).start
            return ("sunset", isToday ? String(localized: "No more sun here today", bundle: .app)
                : String(localized: "No more sun here that day", bundle: .app))
        case .sunrise(let up, let here):
            let t = clock(up)
            guard let here else { return ("sunrise.fill", String(localized: "Sunrise \(t)", bundle: .app)) }
            let first = clock(here)
            return ("sunrise.fill", String(localized: "Sunrise \(t), sun here from \(first)", bundle: .app))
        case .lights(true): return ("lightbulb.fill", String(localized: "Lights on this court", bundle: .app))
        case .lights(false): return ("lightbulb.slash", String(localized: "No lights on this court", bundle: .app))
        case .sunset(let d): let t = clock(d); return ("sunset.fill", String(localized: "Sunset \(t)", bundle: .app))
        case .sheltered: return ("umbrella.fill", String(localized: "Sheltered from sun and rain", bundle: .app))
        case .nothing: return ("sun.max", "")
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

extension Sky {
    /// What the court has instead of the sun.
    var name: LocalizedStringKey {
        switch self {
        case .open: "In the sun"
        case .cloud: "Overcast"
        case .fog: "Fog"
        case .rain: "Rain"
        case .snow: "Snow"
        case .storm: "Thunderstorm"
        }
    }
}
