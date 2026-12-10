import PistaSolKit
import SwiftUI

@main
struct PistaSolApp: App {
    @State private var model = AppModel.load()
    @State private var language: AppLanguage = {
        let lang = AppLanguage.current
        lang.apply()
        return lang
    }()

    var body: some Scene {
        WindowGroup {
            Group {
                if let model {
                    // the navigation stack hosts the toolbar that the iPhone Duo shows in its vertical bar
                    NavigationStack { ContentView(model: model, language: $language) }
                } else {
                    Text("City data is missing from the app.").font(StyleE.serif(17))
                }
            }
            // The map style and every card are designed for light; dark mode made the lists unreadable.
            .preferredColorScheme(.light)
            .environment(\.locale, language.locale)
            // rebuild every view when the language changes so all text is looked up again
            .id(language)
            .onChange(of: language) { _, lang in lang.apply() }
        }
    }
}

struct ContentView: View {
    @Bindable var model: AppModel
    @Binding var language: AppLanguage
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showSearch = false
    @State private var showSettings = false

    /// Changes only when the selected court or the local day changes, not while scrubbing within a day.
    private var weatherKey: String {
        guard let court = model.selectedCourt else { return "" }
        return WeatherStore.key(model.weatherPlace(for: court), model.date, model.timeZone)
    }

    var body: some View {
        ZStack {
            MapView(model: model).ignoresSafeArea()
            PlaceLabelsOverlay(labels: model.placeLabels).ignoresSafeArea().allowsHitTesting(false)
            if horizontalSizeClass == .regular {
                // wide screens (iPhone Duo open): the card is a panel on the leading half, clear of the fold,
                // and the map keeps the other half
                GeometryReader { geo in
                    VStack(spacing: 8) {
                        // the unfolded screen has no top inset and a large rounded corner: keep the bar clear of it
                        TopBar(model: model, language: $language, systemBar: model.hasVerticalBar)
                            .padding(.top, 16).padding(.leading, 10)
                        Spacer(minLength: 0)
                        HStack(alignment: .bottom, spacing: 0) {
                            // leading edge in line with the top bar's (24 pt from the screen edge)
                            BottomPanel(model: model, side: true)
                                .frame(width: min(440, geo.size.width / 2 - 28))
                                .padding(.leading, 14)
                            Spacer(minLength: 0)
                            if !model.hasVerticalBar {
                                LocateButton(model: model).padding(.trailing, 24).padding(.bottom, 16)
                            }
                        }
                    }
                }
            } else {
            VStack {
                TopBar(model: model, language: $language, tools: model.toolsPlacement, systemBar: model.hasVerticalBar)
                    // devices whose safe area has no top inset (iPhone Duo) still need air under the rounded corner
                    .padding(.top, 10)
                Spacer()
                BottomPanel(model: model)
                    // the locate button floats just above the card's trailing corner, moving with it
                    .overlay(alignment: .topTrailing) {
                        if !model.hasVerticalBar, model.toolsPlacement == .hangingLocateFloats {
                            // 44 pt button, 10 pt clear of the card's top edge
                            LocateButton(model: model)
                                .padding(.trailing, 14)
                                .offset(y: -54)
                        }
                    }
            }
            }
        }
        // with a vertical bar the toolbar's horizontal bar stays empty (its items and the status sit in the
        // vertical bar), so the content keeps the top room it would otherwise give up to it
        .ignoresSafeArea(.container, edges: model.hasVerticalBar ? .top : [])
        .background { VerticalBarReader { model.hasVerticalBar = $0 } }
        .toolbar {
            if model.hasVerticalBar {
                VerticalBarTools(model: model, showSearch: $showSearch, showSettings: $showSettings)
            }
        }
        .toolbar(model.hasVerticalBar ? .visible : .hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSearch) { SearchSheet(model: model).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showSettings) { SettingsSheet(language: $language).presentationDetents([.large]) }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                Text(LocalizedStringKey(toast)).font(StyleE.serif(14, bold: true)).foregroundStyle(Color(StyleE.sheet))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Color(StyleE.ink)))
                    .padding(.top, 70)
                    .task { try? await Task.sleep(for: .seconds(2.5)); model.toast = nil }
            }
        }
        .onChange(of: model.location.notice) { _, notice in
            guard let notice else { return }
            model.toast = notice
            model.location.notice = nil
        }
        .onChange(of: model.location.recentreCount) { _, _ in
            guard let p = model.location.recentreTarget else { return }
            if model.isInsideCity(p) { model.flyZoom = 15; model.flyTo = p } else { model.toast = "You're outside Barcelona" }
        }
        .task(id: weatherKey) {
            guard let court = model.selectedCourt else { return }
            model.weatherStore.load(place: model.weatherPlace(for: court), at: court.center, day: model.date, timeZone: model.timeZone)
        }
    }
}

/// Bottom card: the time slider (the court sheet joins it in the next step).
struct BottomPanel: View {
    @Bindable var model: AppModel
    /// A side panel on wide screens: always shows the whole card, scrolling only when it does not fit.
    var side = false
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if side, let court = model.selectedCourt {
                ViewThatFits(in: .vertical) {
                    sideContent(court)
                    ScrollView { sideContent(court) }
                }
            } else if let court = model.selectedCourt {
                Capsule().fill(Color(StyleE.secondaryText).opacity(0.4)).frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle().inset(by: -12))
                    .onTapGesture { withAnimation(.snappy) { expanded.toggle() } }
                    .gesture(DragGesture(minimumDistance: 8).onEnded { g in
                        withAnimation(.snappy) { expanded = g.translation.height < 0 }
                    })
                    .accessibilityLabel(expanded ? Text("Collapse") : Text("Expand"))
                if expanded {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            CourtSheet(model: model, court: court)
                            CourtDetail(model: model, court: court)
                        }
                    }
                    .frame(maxHeight: 560)
                } else {
                    CourtSheet(model: model, court: court)
                        .gesture(DragGesture(minimumDistance: 20).onEnded { g in
                            if g.translation.height < -30 { withAnimation(.snappy) { expanded = true } }
                        })
                }
            }
            TimeControls(model: model)
        }
        .onChange(of: model.selectedCourtID) { _, id in if id == nil { expanded = false } }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(StyleE.sheet)).shadow(color: .black.opacity(0.12), radius: 8, y: -2))
        .padding(.horizontal, 10)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.panelFrame = $0 }
        .padding(.bottom, 6)
    }
}

extension BottomPanel {
    fileprivate func sideContent(_ court: Court) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CourtSheet(model: model, court: court)
            CourtDetail(model: model, court: court)
        }
    }
}

/// Round button over the bottom card's trailing corner, in reach of the thumb, that recentres the map on the user.
struct LocateButton: View {
    @Bindable var model: AppModel
    /// Inside a group that draws the background.
    var plain = false

    var body: some View {
        Button {
            if model.location.denied {
                model.toast = "Location is off for Pista Sol in Settings"
            } else {
                model.location.locate()
            }
        } label: {
            MapControlIcon(systemName: model.location.location == nil ? "location" : "location.fill",
                           size: plain ? 40 : 44, plain: plain)
        }
        .accessibilityLabel("Show my location")
    }
}
