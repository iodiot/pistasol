import PistaSolKit
import SwiftUI

/// The language, the city's data and where it comes from, and About.
struct SettingsSheet: View {
    /// The language in use; picking another one closes Settings and hands it to `pick`.
    let language: AppLanguage
    let pick: (AppLanguage) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(CityStore.self) private var cities
    @Environment(\.openURL) private var openURL
    @State private var showSources = false

    private static let website = URL(string: "https://iodiot.github.io/pistasol/")!
    private static let support = URL(string: "https://iodiot.github.io/pistasol/support/")!

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }

    /// The views behind are rebuilt in a newly picked language once Settings has closed: rebuilding them while it is
    /// still up would pull it down mid-presentation.
    private var chosenLanguage: Binding<AppLanguage> {
        Binding(get: { language }, set: { picked in
            guard picked != language else { return }
            pick(picked)
            dismiss()
        })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // a menu of its own rather than the picker's, which keeps to the system's font
                    LabeledContent("Language") {
                        Menu {
                            Picker("Language", selection: chosenLanguage) {
                                ForEach(AppLanguage.allCases) { Text($0.nativeName).tag($0) }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(language.nativeName).font(StyleE.serif(15))
                                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(Color(StyleE.ink))
                        }
                    }
                }
                cityData
                Section {
                    let sources = cities.model?.pack.manifest.sources ?? []
                    DisclosureGroup(isExpanded: $showSources) {
                        ForEach(sources, id: \.self) { source in
                            LabeledContent(source.name, value: source.licence)
                        }
                    } label: {
                        LabeledContent("Data sources") { if !showSources { Text(sources.count, format: .number) } }
                    }
                } footer: {
                    Text("Map data © OpenStreetMap contributors. Weather: Apple Weather or Open-Meteo. Sun positions are calculated on the phone.")
                        .font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
                Section {
                    Button {
                        Rating.openedStore()
                        openURL(Rating.storePage)
                    } label: {
                        Label("Rate Pista Sol", systemImage: "star")
                    }
                    Link(destination: Self.website) { Label("Website", systemImage: "globe") }
                    Link(destination: Self.support) { Label("Support", systemImage: "questionmark.circle") }
                    LabeledContent {
                        Text(verbatim: "\(version) (\(build))")
                    } label: {
                        Label("Version", systemImage: "info.circle")
                    }
                } header: {
                    Text("About")
                } footer: {
                    signature
                }
            }
            .font(StyleE.serif(15))
            .tint(Color(StyleE.ink))
            .scrollContentBackground(.hidden)
            .background(Color(StyleE.sheet).ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // a title with a symbol, which the system can put in the iPhone Duo's vertical bar. A label of one's own
                // (`Image` alone) goes blank there, and takes no taps, when the Duo unfolds.
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}

extension SettingsSheet {
    /// How fresh the city's courts and map are, and a way to look for newer ones.
    @ViewBuilder private var cityData: some View {
        if let manifest = cities.model?.pack.manifest {
            Section("City data") {
                LabeledContent {
                    if let day = packDay(manifest.version), let date = day.date {
                        // the day as the pack's version names it, whatever the phone's calendar
                        Text(date.formatted(.dateTime.day().month().year().locale(language.locale)))
                    }
                } label: {
                    Text(manifest.name)
                }
                if let progress = cities.progress[manifest.city] {
                    LabeledContent("Downloading new data") {
                        ProgressView(value: progress).frame(width: 110)
                    }
                } else if let update = cities.currentUpdate {
                    if cities.failed == manifest.city {
                        Text(String(localized: "The download of \(manifest.name) failed. Try again.", bundle: .app))
                            .font(StyleE.serif(13)).foregroundStyle(Color(StyleE.accent))
                    }
                    let size = update.sizeText
                    Button {
                        Task { await cities.download(update, thenShow: false) }
                    } label: {
                        Label(String(localized: "New data · \(size)", bundle: .app), systemImage: "arrow.down.circle.fill")
                            .font(StyleE.serif(15, bold: true))
                    }
                } else {
                    Button { Task { await cities.checkForNewData() } } label: {
                        HStack {
                            Text("Check for new data")
                            Spacer()
                            if cities.checking {
                                ProgressView()
                            } else if cities.indexFailed {
                                Text("No connection").foregroundStyle(Color(StyleE.secondaryText))
                            } else if cities.foundNothingNew {
                                Label("Up to date", systemImage: "checkmark").foregroundStyle(Color(StyleE.secondaryText))
                            }
                        }
                    }
                    .disabled(cities.checking)
                }
            }
        }
    }

    /// Who made it, under everything else.
    private var signature: some View {
        VStack(spacing: 3) {
            Image(systemName: "sun.max.fill").font(.system(size: 20)).foregroundStyle(Color(StyleE.courtSun))
                .padding(.bottom, 3)
            Text("Mike Smahin").font(StyleE.serif(17, italic: true, bold: true)).foregroundStyle(Color(StyleE.ink))
            Text(verbatim: "2026").font(StyleE.serif(13)).foregroundStyle(Color(StyleE.secondaryText))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 26).padding(.bottom, 14)
        .accessibilityElement(children: .combine)
    }
}

/// Small round button in the right-hand column that opens Settings.
struct SettingsButton: View {
    let model: AppModel
    /// Inside a group that draws the background.
    var plain = false

    var body: some View {
        Button { model.showSettings = true } label: {
            MapControlIcon(systemName: "gearshape", plain: plain)
        }
        .accessibilityLabel("Settings")
    }
}

extension View {
    /// Settings over the whole screen, its cream filling every corner; a language picked there is applied once it has closed.
    func settingsCover(isPresented: Binding<Bool>, language: Binding<AppLanguage>) -> some View {
        modifier(SettingsCover(isPresented: isPresented, language: language))
    }
}

private struct SettingsCover: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var language: AppLanguage
    @State private var picked: AppLanguage?

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented, onDismiss: {
            // the strings switch first, so the views rebuilt for the new language look them up in it
            if let picked { picked.apply(); language = picked }
            picked = nil
        }) {
            SettingsSheet(language: language) { picked = $0 }
        }
    }
}
