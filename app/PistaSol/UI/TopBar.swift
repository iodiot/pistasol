import PistaSolKit
import SwiftUI

/// Height of the top bar's capsules.
private let topBarHeight: CGFloat = 40

struct TopBar: View {
    @Bindable var model: AppModel
    @Binding var language: AppLanguage
    @Binding var showSearch: Bool
    @Binding var showCities: Bool
    @Binding var showDate: Bool
    /// Where the map tools go; regular width keeps the locate button over the map's corner.
    var tools: ToolsPlacement = .hangingLocateFloats
    /// The tools (search included) live in the system's vertical bar, so the bar shows only the city and the time.
    var systemBar = false
    @Environment(CityStore.self) private var cities

    var body: some View {
        // one row: the place (search and city) on the leading side, the time on the trailing side
        ViewThatFits(in: .horizontal) {
            row(withCount: true)
            row(withCount: false)
            VStack(alignment: .trailing, spacing: 8) {
                HStack { place(withCount: false); Spacer(minLength: 0) }
                HStack(spacing: 10) { if toolsInBar { toolsGroup(.horizontal) }; dateButton }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { model.topBarBottom = $0 }
        // otherwise the map tools hang 10 pt under the row's trailing end, over the map, taking no room from the card
        .overlay(alignment: .bottomTrailing) {
            // the guide sits on a container: SwiftUI drops it from a view inside an `if`
            VStack { if !systemBar, tools != .inBar { toolsGroup(.vertical) } }
                .alignmentGuide(.bottom) { $0[.top] - 10 }
        }
        .padding(.horizontal, 14)
        // the largest text sizes would not leave the city and the time side by side, or even on the screen
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func row(withCount: Bool) -> some View {
        HStack(spacing: 10) {
            place(withCount: withCount)
            Spacer(minLength: 10)
            if toolsInBar { toolsGroup(.horizontal) }
            dateButton
        }
    }

    private var toolsInBar: Bool { !systemBar && tools == .inBar }

    private func toolsGroup(_ axis: Axis) -> some View {
        MapToolsGroup(model: model, language: $language, withLocate: tools != .hangingLocateFloats, axis: axis)
    }

    /// Search and the city in one capsule: the magnifier finds a court, the name opens the city.
    private func place(withCount: Bool) -> some View {
        HStack(spacing: 0) {
            if !systemBar {
                Button { showSearch = true } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold))
                        .frame(width: 42, height: topBarHeight)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Find a court")
                Rectangle().fill(Color(StyleE.secondaryText).opacity(0.3)).frame(width: 1, height: 20)
            }
            Button { showCities = true } label: {
                HStack(spacing: 6) {
                    Text(model.pack.manifest.name).font(StyleE.serif(15, bold: true)).lineLimit(1).fixedSize()
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        // new data for this city: a dot, and the city's card says more
                        .overlay(alignment: .topTrailing) {
                            if cities.currentUpdate != nil {
                                Circle().fill(Color(StyleE.accent)).frame(width: 7, height: 7).offset(x: 5, y: -6)
                                    .accessibilityLabel("New data")
                            }
                        }
                    if withCount {
                        Text("\(model.visibleCourts.count) courts").font(StyleE.serif(12))
                            .foregroundStyle(Color(StyleE.secondaryText)).lineLimit(1).fixedSize()
                    }
                }
                .padding(.leading, systemBar ? 14 : 10).padding(.trailing, 14).padding(.vertical, 4)
                .frame(minHeight: topBarHeight)
                .contentShape(Rectangle())
            }
        }
        .foregroundStyle(Color(StyleE.sheetText))
        .background(Capsule().fill(Color(StyleE.sheet).opacity(0.96)))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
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
                    timeLabel(day + clockLabel(model.date, timeZone: model.timeZone), icon: isSunUp ? "sun.max.fill" : "moon.fill")
                }
                .font(StyleE.serif(14, bold: true))
                .foregroundStyle(Color(StyleE.sheet))
                .padding(.horizontal, 14).padding(.vertical, 4)
                .frame(minHeight: topBarHeight)
                .background(Capsule().fill(Color(StyleE.ink)))
            }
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

/// Filters and settings (and locate, when it has no room over the card) in one light capsule: stacked under
/// the time, or in a row inside the top bar when the card leaves no room under it.
struct MapToolsGroup: View {
    @Bindable var model: AppModel
    @Binding var language: AppLanguage
    var withLocate = false
    var axis: Axis = .vertical

    var body: some View {
        let layout = axis == .vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            if withLocate {
                LocateButton(model: model, plain: true)
                divider
            }
            FiltersButton(model: model, plain: true)
            divider
            SettingsButton(language: $language, plain: true)
        }
        .background(Capsule().fill(Color(StyleE.sheet).opacity(0.96)))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
    }

    private var divider: some View {
        Rectangle().fill(Color(StyleE.secondaryText).opacity(0.3))
            .frame(width: axis == .vertical ? 20 : 1, height: axis == .vertical ? 1 : 20)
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
        VStack(alignment: .leading, spacing: 14) {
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
                ForEach(cities.cities) { entry in
                    row(entry)
                    if entry.id != cities.cities.last?.id { Divider() }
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
        return HStack(spacing: 12) {
            Button {
                if installed {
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
                        } else if installed, cities.hasUpdate(entry) {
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
            if installed, progress == nil, cities.hasUpdate(entry) {
                let s = entry.sizeText
                Button(String(localized: "Update · \(s)", bundle: .app)) {
                    Task { await cities.download(entry, thenShow: false) }
                }
                .font(StyleE.serif(12, bold: true))
            }
        }
        .padding(.vertical, 10)
        .contextMenu {
            if cities.isDownloaded(entry.id), !current {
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
            Button("Now") { model.date = .now; card.close() }.font(StyleE.serif(16, bold: true))
        })
        CardScroll {
            DatePicker("Day", selection: dayBinding, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.timeZone, model.timeZone)
                .tint(Color(StyleE.ink))
        }
    }

    /// Changing the day keeps the time of day.
    private var dayBinding: Binding<Date> {
        Binding(get: { model.date }, set: { newDay in
            model.date = sameWallTime(as: model.date, onDayOf: newDay, timeZone: model.timeZone)
        })
    }
}
