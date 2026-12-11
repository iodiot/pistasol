import SwiftUI

/// The language, where the data comes from, and About.
struct SettingsSheet: View {
    /// The language in use; picking another one closes Settings and hands it to `pick`.
    let language: AppLanguage
    let pick: (AppLanguage) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(CityStore.self) private var cities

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
                Section {
                    ForEach(cities.model?.pack.manifest.sources ?? [], id: \.self) { source in
                        LabeledContent(source.name, value: source.licence)
                    }
                } header: {
                    Text("Data sources")
                } footer: {
                    Text("Map data © OpenStreetMap contributors. Weather: Apple Weather or Open-Meteo. Sun positions are calculated on the phone.")
                        .font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
                Section("About") {
                    Link(destination: Self.website) { Label("Website", systemImage: "globe") }
                    Link(destination: Self.support) { Label("Support", systemImage: "questionmark.circle") }
                    LabeledContent {
                        Text(verbatim: "\(version) (\(build))")
                    } label: {
                        Label("Version", systemImage: "info.circle")
                    }
                }
            }
            .font(StyleE.serif(15))
            .tint(Color(StyleE.ink))
            .scrollContentBackground(.hidden)
            .background(Color(StyleE.sheet).ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // a symbol, which the system can put in the iPhone Duo's vertical bar; a word stays above the list
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
        }
    }
}

/// Small round button in the right-hand column that opens Settings.
struct SettingsButton: View {
    @Binding var language: AppLanguage
    /// Inside a group that draws the background.
    var plain = false
    @State private var show = false

    var body: some View {
        Button { show = true } label: {
            MapControlIcon(systemName: "gearshape", size: 40, plain: plain)
        }
        .accessibilityLabel("Settings")
        .settingsCover(isPresented: $show, language: $language)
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
