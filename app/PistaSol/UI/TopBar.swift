import PistaSolKit
import SwiftUI

struct TopBar: View {
    @Bindable var model: AppModel
    @Binding var showSearch: Bool
    @Binding var showCities: Bool
    @Binding var showDate: Bool
    /// Search and the map tools live in the system's vertical bar, so the bar shows only the city and the time.
    var systemBar = false
    @Environment(CityStore.self) private var cities

    var body: some View {
        // one row: the place (search and city) on the leading side, the time on the trailing side
        ViewThatFits(in: .horizontal) {
            row(withCount: true)
            row(withCount: false)
            VStack(alignment: .trailing, spacing: 8) {
                HStack { place(withCount: false); Spacer(minLength: 0) }
                dateButton
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { model.topBarBottom = $0 }
        .padding(.horizontal, mapControlMargin)
        // the largest text sizes would not leave the city and the time side by side, or even on the screen
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func row(withCount: Bool) -> some View {
        HStack(spacing: 10) {
            place(withCount: withCount)
            Spacer(minLength: 10)
            dateButton
        }
    }

    /// Search and the city in one capsule: the magnifier finds a court, the name opens the city.
    private func place(withCount: Bool) -> some View {
        HStack(spacing: 0) {
            if !systemBar {
                Button { showSearch = true } label: {
                    MapControlIcon(systemName: "magnifyingglass")
                }
                .accessibilityLabel("Find a court")
                Rectangle().fill(Color(StyleE.secondaryText).opacity(0.3)).frame(width: 1, height: 20)
            }
            Button { showCities = true } label: {
                HStack(spacing: 6) {
                    Text(model.pack.manifest.name).font(StyleE.serif(15, bold: true)).lineLimit(1).fixedSize()
                    // new data for this city: a dot of its own after the name, and the city's card says more
                    if cities.currentUpdate != nil {
                        Circle().fill(Color(StyleE.accent)).frame(width: 8, height: 8).accessibilityLabel("New data")
                    }
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    if withCount {
                        Text("\(model.visibleCourts.count) courts").font(StyleE.serif(12))
                            .foregroundStyle(Color(StyleE.secondaryText)).lineLimit(1).fixedSize()
                    }
                }
                .padding(.leading, systemBar ? 14 : 10).padding(.trailing, 14).padding(.vertical, 4)
                .frame(minHeight: mapControlSize)
                .contentShape(Rectangle())
            }
        }
        .foregroundStyle(Color(StyleE.sheetText))
        .mapControlBackground()
    }

    private var dateButton: some View {
            let day = dayLabel
            return Button { showDate = true } label: {
                // as wide as the widest time of the day: the digits differ in width, and a pill that followed them
                // moved as the slider did, with the courts' count beside it coming and going as it fitted or not
                ZStack(alignment: .leading) {
                    ForEach(0..<10) { digit in
                        timeLabel(day + "\(digit)\(digit):\(digit)\(digit)", icon: "sun.max.fill")
                    }
                    .hidden()
                    timeLabel(day + clockLabel(model.date, timeZone: model.timeZone), icon: isSunUp ? SunMark.symbol(model.sky) : "moon.fill")
                }
                .font(StyleE.serif(14, bold: true))
                .foregroundStyle(Color(StyleE.sheet))
                .padding(.horizontal, 14).padding(.vertical, 4)
                .frame(minHeight: mapControlSize)
                .mapControlBackground(Color(StyleE.ink), edge: false)
            }
            .accessibilityLabel(Text("Time of day"))
            .accessibilityValue(Text(verbatim: day + clockLabel(model.date, timeZone: model.timeZone)))
        }

    private func timeLabel(_ time: String, icon: String) -> some View {
        HStack(spacing: 5) {
            ZStack {
                // the sun is wider than the moon
                Image(systemName: "sun.max.fill").hidden()
                Image(systemName: icon)
            }
            Text(time).lineLimit(1).fixedSize()
        }
    }

    private var isSunUp: Bool {
        sunPosition(at: model.date, lat: model.center.lat, lon: model.center.lon).isUp
    }

    private var dayLabel: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = model.timeZone
        if cal.isDate(model.date, inSameDayAs: .now) { return "" }
        let f = DateFormatter()
        f.timeZone = model.timeZone
        f.locale = AppLanguage.current.locale
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return f.string(from: model.date) + " · "
    }
}

/// Settings, filters and, nearest the thumb, locate, in one capsule over the card's trailing corner; locate alone where
/// there is no room for more.
struct MapToolsGroup: View {
    @Bindable var model: AppModel
    var locateOnly = false

    var body: some View {
        VStack(spacing: 0) {
            if !locateOnly {
                SettingsButton(model: model)
                divider
                FiltersButton(model: model)
                divider
            }
            LocateButton(model: model)
        }
        .mapControlBackground()
    }

    private var divider: some View {
        Rectangle().fill(Color(StyleE.secondaryText).opacity(0.3))
            .frame(width: 20, height: 1)
    }
}

struct CityPicker: View {
    let model: AppModel
    @Environment(CityStore.self) private var cities
    @Environment(CardControl.self) private var card
    @State private var showSources = false

    var body: some View {
        if showSources {
            CardHeader("Data sources", back: { withAnimation(.snappy) { showSources = false } })
            AttributionView(manifest: model.pack.manifest)
                .padding(.horizontal, -20)
                .containerRelativeFrame(.vertical) { height, _ in height * 0.6 }
        } else {
            CardHeader("City")
            CardScroll { list }
        }
    }

    private var list: some View {
        let groups = byCountry(cities.cities)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                if cities.cities.isEmpty {
                    // no list of cities yet (offline): the city on screen
                    HStack {
                        Text(model.pack.manifest.name).font(StyleE.serif(17))
                        Spacer()
                        Image(systemName: "checkmark")
                    }
                    .padding(.vertical, 10)
                }
                ForEach(groups) { country in
                    if let code = country.code {
                        CountryHeader(code: code).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, country.id == groups.first?.id ? 0 : 18).padding(.bottom, 2)
                    }
                    ForEach(country.cities) { entry in
                        row(entry)
                        if entry.id != country.cities.last?.id { Divider() }
                    }
                }
            }
            if let failed = cities.failed, let name = cities.cities.first(where: { $0.id == failed })?.name {
                Text(String(localized: "The download of \(name) failed. Try again.", bundle: .app))
                    .font(StyleE.serif(13)).foregroundStyle(Color(StyleE.accent))
            }
            Text("More cities are coming.").font(StyleE.serif(13, italic: true)).foregroundStyle(Color(StyleE.secondaryText))
            Button("Data sources") { withAnimation(.snappy) { showSources = true } }
                .font(StyleE.serif(15))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A city: tap to show it, downloading it first when it is not on the phone yet.
    private func row(_ entry: CityEntry) -> some View {
        let installed = cities.isInstalled(entry.id)
        let current = entry.id == cities.currentCity
        let progress = cities.progress[entry.id]
        let hasUpdate = installed && cities.hasUpdate(entry)
        return HStack(spacing: 12) {
            Button {
                if cities.isInstalled(entry.id) {
                    card.close { cities.show(entry.id) }
                } else {
                    Task { await cities.download(entry, thenShow: true) }
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.name).font(StyleE.serif(17))
                        if let progress {
                            if installed {
                                Text("Downloading new data").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                            }
                            ProgressView(value: progress).tint(Color(StyleE.ink)).frame(maxWidth: 180)
                        } else if hasUpdate {
                            Text("New data").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.accent))
                        } else if !installed {
                            let s = entry.sizeText
                            Text(String(localized: "Download · \(s)", bundle: .app))
                                .font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                        }
                    }
                    Spacer()
                    if current {
                        Image(systemName: "checkmark")
                    } else if !installed && progress == nil {
                        Image(systemName: "arrow.down.circle").font(.system(size: 18))
                    }
                }
                .contentShape(Rectangle())
            }
            .disabled(progress != nil)
            if hasUpdate, progress == nil {
                let s = entry.sizeText
                Button(String(localized: "Update · \(s)", bundle: .app)) {
                    Task { await cities.download(entry, thenShow: false) }
                }
                .font(StyleE.serif(12, bold: true))
            }
        }
        .padding(.vertical, 10)
        .contextMenu {
            if cities.isInstalled(entry.id), !current {
                Button(String(localized: "Delete download", bundle: .app), systemImage: "trash", role: .destructive) {
                    cities.deleteDownload(entry.id)
                }
            }
        }
    }
}

struct DateSheet: View {
    @Bindable var model: AppModel
    @Environment(CardControl.self) private var card

    var body: some View {
        CardHeader("Day", accessory: {
            Button("Now") { model.showNow(); card.close() }.font(StyleE.serif(16, bold: true))
        })
        CardScroll {
            DayCalendar(day: dayBinding, timeZone: model.timeZone)
        }
    }

    /// Changing the day keeps the time of day.
    private var dayBinding: Binding<Date> {
        Binding(get: { model.date }, set: { newDay in
            model.date = sameWallTime(as: model.date, onDayOf: newDay, timeZone: model.timeZone)
        })
    }
}

/// The system's calendar, always of one size: SwiftUI's own gives it less room at first than after a day is picked,
/// and its rows jump apart. Six weeks fit.
private struct DayCalendar: UIViewRepresentable {
    @Binding var day: Date
    let timeZone: TimeZone

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker(frame: CGRect(x: 0, y: 0, width: 340, height: 360))
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .inline
        picker.tintColor = StyleE.ink
        picker.setContentHuggingPriority(.defaultLow, for: .vertical)
        picker.setContentHuggingPriority(.defaultLow, for: .horizontal)
        picker.addTarget(context.coordinator, action: #selector(Coordinator.picked), for: .valueChanged)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.pick = { day = $0 }
        if picker.locale != context.environment.locale { picker.locale = context.environment.locale }
        if picker.timeZone != timeZone { picker.timeZone = timeZone }
        if picker.date != day { picker.date = day }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIDatePicker, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 340, height: 360)
    }

    @MainActor final class Coordinator: NSObject {
        var pick: (Date) -> Void = { _ in }
        @objc func picked(_ picker: UIDatePicker) { pick(picker.date) }
    }
}
