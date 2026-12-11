import PistaSolKit
import StoreKit
import SwiftUI

@main
struct PistaSolApp: App {
    @State private var cities = CityStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var language: AppLanguage = {
        AppLanguage.atLaunch()
    }()

    var body: some Scene {
        WindowGroup {
            Group {
                if let model = cities.model {
                    // the navigation stack hosts the toolbar that the iPhone Duo shows in its vertical bar;
                    // another city is a new map, so everything is built afresh for it
                    NavigationStack { ContentView(model: model, language: $language) }
                        .id(ObjectIdentifier(model))
                } else {
                    FirstCityView()
                }
            }
            // The map style and every card are designed for light; dark mode made the lists unreadable.
            .preferredColorScheme(.light)
            .environment(\.locale, language.locale)
            .environment(cities)
            // the newest list of cities, and newer data for the ones on the phone (again after a few hours away)
            .task { await cities.start() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .background { cities.left() }
                guard phase == .active else { return }
                cities.cameBack()
                Rating.used()
                Task { await cities.start() }
            }
            // where the person is decides the city: a downloaded one comes up, another is offered
            .alert(cities.offer.map { String(localized: "You're in \($0.name)", bundle: .app) } ?? "",
                   isPresented: Binding(get: { cities.offer != nil }, set: { if !$0 { cities.offer = nil } }),
                   presenting: cities.offer) { entry in
                Button(String(localized: "Download", bundle: .app)) {
                    cities.model?.toast = String(localized: "Downloading \(entry.name)…", bundle: .app)
                    Task { await cities.download(entry, thenShow: true) }
                }
                Button(String(localized: "Not now", bundle: .app), role: .cancel) {}
            } message: { entry in
                let size = entry.sizeText
                Text(String(localized: "Download the courts and the map of \(entry.name) (\(size))?", bundle: .app))
            }
        }
    }
}

struct ContentView: View {
    @Bindable var model: AppModel
    @Binding var language: AppLanguage
    @Environment(CityStore.self) private var cities
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    // here, above the bar: folding or unfolding the iPhone Duo rebuilds the bar, and what it opened stays open
    @State private var showSearch = false
    @State private var showCities = false
    @State private var showDate = false
    /// The room the iPhone Duo's vertical bar takes on the trailing side.
    @State private var barInset: CGFloat = 0

    /// Changes only when the selected court or the local day changes, not while scrubbing within a day.
    private var weatherKey: String {
        guard let court = model.selectedCourt else { return "" }
        return WeatherStore.key(model.weatherPlace(for: court), model.date, model.timeZone)
    }

    var body: some View {
        ZStack {
            // the map stays as it is when the language changes: a new one would load its style and work out
            // every court's sun again
            MapView(model: model).ignoresSafeArea()
            CourtNumbersOverlay(labels: model.courtNumberLabels).ignoresSafeArea().allowsHitTesting(false)
            PlaceLabelsOverlay(labels: model.placeLabels).ignoresSafeArea().allowsHitTesting(false)
            // the bar and the card are rebuilt when the language changes, so all their text is looked up again
            controls.id(language)
        }
        // with a vertical bar the toolbar's horizontal bar stays empty (its items and the status sit in the
        // vertical bar), so the content keeps the top room it would otherwise give up to it
        .ignoresSafeArea(.container, edges: model.hasVerticalBar ? .top : [])
        .background { VerticalBarReader { model.hasVerticalBar = $0 } }
        .background {
            Color.clear.onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { barInset = $0 }
        }
        .toolbar {
            if model.hasVerticalBar {
                // a closed Duo's card comes up under the bar: there it holds only what closes the card, as a sheet's does
                if horizontalSizeClass == .compact, model.selectedCourtID != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { model.selectedCourtID = nil }
                    }
                } else {
                    VerticalBarTools(model: model, showSearch: $showSearch, showSettings: $model.showSettings)
                }
            }
        }
        .toolbar(model.hasVerticalBar ? .visible : .hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .searchCover(isPresented: $showSearch, model: model)
        .bottomCard(isPresented: $showCities, system: isDuo) { CityPicker(model: model) }
        .bottomCard(isPresented: $showDate, system: isDuo) { DateSheet(model: model) }
        .settingsCover(isPresented: $model.showSettings, language: $language)
        .fixCover(isPresented: $model.fixing, model: model)
        .overlay(alignment: .top) {
            if let toast = model.toast {
                Text(LocalizedStringKey(toast)).font(StyleE.serif(14, bold: true)).foregroundStyle(Color(StyleE.sheet))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Color(StyleE.ink)))
                    .padding(.top, 70)
                    .task { try? await Task.sleep(for: .seconds(2.5)); model.toast = nil }
            }
        }
        // a court looked at and its card closed: the one moment a rating is asked for, and rarely
        .onChange(of: model.selectedCourtID) { old, new in
            guard old != nil, new == nil, Rating.isDue else { return }
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                guard model.selectedCourtID == nil, !showSearch, !showCities, !showDate, !model.showSettings else { return }
                Rating.asked()
                requestReview()
            }
        }
        // the first fix often comes before this view: look at the one there is, too
        .onChange(of: model.location.location.map { "\($0.latitude),\($0.longitude)" }, initial: true) { _, _ in
            guard let c = model.location.location else { return }
            cities.locationChanged(GeoPoint(lon: c.longitude, lat: c.latitude))
        }
        .onChange(of: model.location.notice) { _, notice in
            guard let notice else { return }
            model.toast = notice
            model.location.notice = nil
        }
        .onChange(of: model.location.recentreCount) { _, _ in
            guard let p = model.location.recentreTarget else { return }
            if model.isInsideCity(p) { model.flyZoom = 15; model.flyTo = p } else { 
                let city = model.pack.manifest.name
                model.toast = String(localized: "You're outside \(city)", bundle: .app)
            }
        }
        .task(id: weatherKey) { loadWeather() }
        // the app comes back: to now after a while away, else to where it was
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.left() } else if phase == .active { model.cameBack() }
        }
        // each minute the time shown moves on with the clock, and a forecast that is old or did not come is fetched
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                model.tick()
                loadWeather()
                let past = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
                try? await Task.sleep(for: .seconds(60.1 - past))
            }
        }
        // new data for the city waits while something is open over the map
        .onChange(of: isBusy, initial: true) { _, busy in
            model.isBusy = busy
            model.isOccupied = busy && !showCities
            guard !busy else { return }
            Task {
                // what was open has to be off the screen first
                try? await Task.sleep(for: .seconds(0.8))
                cities.showNewData()
            }
        }
    }

    private var isBusy: Bool { showSearch || showCities || showDate || model.showSettings || model.fixing || model.isScrubbing }

    private func loadWeather() {
        guard let court = model.selectedCourt else { return }
        model.weatherStore.load(place: model.weatherPlace(for: court), at: court.center, day: model.date, timeZone: model.timeZone)
    }

    /// The iPhone Duo, open or closed.
    private var isDuo: Bool { horizontalSizeClass == .regular || model.hasVerticalBar }

    /// The bar, the card and the map tools over the map.
    @ViewBuilder private var controls: some View {
        if horizontalSizeClass == .regular {
            // wide screens (iPhone Duo open): the card is a panel on the leading half, clear of the fold,
            // and the map keeps the other half
            GeometryReader { geo in
                VStack(spacing: 8) {
                    // the unfolded screen has no top inset and a large rounded corner: keep the bar clear of it
                    TopBar(model: model, showSearch: $showSearch, showCities: $showCities,
                           showDate: $showDate, systemBar: model.hasVerticalBar)
                        .padding(.top, 16).padding(.leading, 10)
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 0) {
                        // leading edge in line with the top bar's (24 pt from the screen edge)
                        BottomPanel(model: model, side: true)
                            .frame(width: min(440, geo.size.width / 2 - 28))
                            .padding(.leading, 14)
                        Spacer(minLength: 0)
                        if !model.hasVerticalBar {
                            MapToolsGroup(model: model).padding(.trailing, mapControlMargin).padding(.bottom, mapControlMargin)
                        }
                    }
                }
            }
        } else {
            VStack {
                TopBar(model: model, showSearch: $showSearch, showCities: $showCities,
                       showDate: $showDate, systemBar: model.hasVerticalBar)
                    // devices whose safe area has no top inset (iPhone Duo) still need air under the rounded corner
                    .padding(.top, 10)
                Spacer(minLength: mapControlMargin)
                BottomPanel(model: model, barInset: barInset)
                    .padding(.trailing, -barInset)
                    // open, the card takes all the height under the top bar
                    .layoutPriority(model.cardExpanded ? 1 : 0)
                    // the map tools float just above the card's trailing corner, moving with it
                    .overlay(alignment: .topTrailing) {
                        // the guide sits on a container: SwiftUI drops it from a view inside an `if`
                        VStack {
                            if !model.hasVerticalBar, model.tools != .none {
                                MapToolsGroup(model: model, locateOnly: model.tools == .locate)
                            }
                        }
                        .padding(.trailing, mapControlMargin)
                        .alignmentGuide(.top) { $0[.bottom] + mapControlMargin }
                    }
            }
        }
    }
}

/// Bottom card: the time slider (the court sheet joins it in the next step).
struct BottomPanel: View {
    @Bindable var model: AppModel
    /// A side panel on wide screens: always shows the whole card, scrolling only when it does not fit.
    var side = false
    /// The card runs to the screen's edge, and an open one rises under the vertical bar: its header keeps clear of it.
    var barInset: CGFloat = 0
    private var expanded: Bool {
        get { model.cardExpanded }
        nonmutating set { model.cardExpanded = newValue }
    }
    /// How far the card follows a finger dragging it down.
    @State private var dragDown: CGFloat = 0
    /// A finger drags it. The system clears it even when it takes the touch away, where a gesture's end never comes.
    @GestureState private var pulling = false

    /// The card answers a finger anywhere on it: pushed up, a folded card opens to its full height at once, without
    /// waiting for the finger to lift; pulled down, it follows the finger, and let go far enough an open card folds
    /// and a folded one closes.
    private var pull: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($pulling) { _, pulling, _ in pulling = true }
            .onChanged { g in
                if dragDown == 0 { Haptics.prepare() }
                if !expanded, g.translation.height < -24, abs(g.translation.height) > abs(g.translation.width) {
                    Haptics.snap()
                    withAnimation(.snappy) { dragDown = 0; expanded = true }
                    return
                }
                dragDown = max(0, g.translation.height)
            }
            .onEnded { g in
                let down = max(g.translation.height, g.predictedEndTranslation.height * 0.5)
                let lowers = dragDown > 0 && down > 70
                if lowers { Haptics.snap() }
                withAnimation(.snappy) {
                    dragDown = 0
                    if lowers {
                        if expanded { expanded = false } else { model.selectedCourtID = nil }
                    }
                }
            }
    }

    /// An open card scrolled to its top and pulled further down folds, as a sheet does.
    private func pulledPastTop(_ overscroll: CGFloat) {
        guard expanded, overscroll < -70 else { return }
        Haptics.snap()
        withAnimation(.snappy) { expanded = false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if side, let court = model.selectedCourt {
                CourtHeader(model: model, court: court)
                ViewThatFits(in: .vertical) {
                    sideContent(court)
                    ScrollView { sideContent(court).padding(.horizontal, 20) }.padding(.horizontal, -20)
                }
            } else if let court = model.selectedCourt {
                // the whole top edge is the handle, not just the small bar
                Capsule().fill(Color(StyleE.secondaryText).opacity(0.4)).frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity, minHeight: 22)
                    .padding(.top, -14)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Haptics.snap()
                        withAnimation(.snappy) { expanded.toggle() }
                    }
                    .gesture(pull)
                    .accessibilityLabel(expanded ? Text("Collapse") : Text("Expand"))
                if expanded {
                    // the club and the close button stay at the top; the rest scrolls under them
                    CourtHeader(model: model, court: court, showClose: !model.hasVerticalBar)
                        .padding(.trailing, barInset)
                        .contentShape(Rectangle())
                        .simultaneousGesture(pull)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            CourtSheet(model: model, court: court, showHeader: false, compact: model.hasVerticalBar)
                            CourtDetail(model: model, court: court)
                        }
                        .padding(.horizontal, 20)
                    }
                    // the scroll is as wide as the card, so the hours run to its edges and are not cut short of them
                    .padding(.horizontal, -20)
                    // open, the card rises to just under the top bar and scrolls inside
                    .frame(maxHeight: .infinity, alignment: .top)
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                        pulledPastTop(y)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        CourtHeader(model: model, court: court, showClose: !model.hasVerticalBar)
                        CourtSheet(model: model, court: court, showHeader: false, compact: model.hasVerticalBar)
                    }
                    .contentShape(Rectangle())
                    // with the buttons inside still pressed by a tap: a finger that moves drags the card
                    .simultaneousGesture(pull)
                }
            }
            TimeControls(model: model)
        }
        .onChange(of: model.selectedCourtID) { _, id in if id == nil { expanded = false } }
        .onChange(of: pulling) { _, pulling in if !pulling, dragDown != 0 { withAnimation(.snappy) { dragDown = 0 } } }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, side ? 8 : 4)
        .frame(maxWidth: side ? nil : .infinity, alignment: .leading)
        .background { cardShape }
        .padding(.horizontal, side ? 10 : 0)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.panelFrame = $0 }
        .padding(.bottom, side ? 6 : 0)
        .offset(y: side ? 0 : dragDown)
    }

    /// A side panel floats with all its corners round; the bottom card spans the screen and runs down under the
    /// home indicator, round only at the top, so no map shows beside or below it.
    @ViewBuilder private var cardShape: some View {
        if side {
            RoundedRectangle(cornerRadius: 22).fill(Color(StyleE.sheet)).shadow(color: .black.opacity(0.12), radius: 8, y: -2)
        } else {
            CardShape()
        }
    }
}

extension BottomPanel {
    fileprivate func sideContent(_ court: Court) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CourtSheet(model: model, court: court, showHeader: false)
            CourtDetail(model: model, court: court)
        }
    }
}

/// Recentres the map on the user.
struct LocateButton: View {
    @Bindable var model: AppModel

    var body: some View {
        Button {
            if model.location.denied {
                model.toast = "Location is off for Pista Sol in Settings"
            } else {
                model.location.locate()
            }
        } label: {
            MapControlIcon(systemName: model.location.location == nil ? "location" : "location.fill")
        }
        .accessibilityLabel("Show my location")
    }
}
