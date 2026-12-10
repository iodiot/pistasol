import SwiftUI

/// Language and About.
struct SettingsSheet: View {
    /// The language in use; picking another one closes Settings and hands it to `pick`.
    let language: AppLanguage
    let pick: (AppLanguage) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(CityStore.self) private var cities

    private static let website = URL(string: "https://iodiot.github.io/pistasol/")!

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }

    var body: some View {
        NavigationStack {
            List {
                Section("Language") {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            // the views behind are rebuilt in the new language once Settings has closed:
                            // rebuilding them while it is still up would pull it down mid-presentation
                            if lang != language { pick(lang) }
                            dismiss()
                        } label: {
                            HStack {
                                Text(lang.nativeName).foregroundStyle(Color(StyleE.sheetText))
                                Spacer()
                                if lang == language {
                                    Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(Color(StyleE.ink))
                                }
                            }
                        }
                    }
                }
                if let sources = cities.model?.pack.manifest.sources, !sources.isEmpty {
                    Section("Data sources") {
                        ForEach(sources, id: \.self) { source in
                            LabeledContent(source.name, value: source.licence)
                        }
                    }
                }
                Section("About") {
                    LabeledContent("Version", value: "\(version) (\(build))")
                    Link(destination: Self.website) {
                        Label("Website", systemImage: "globe")
                    }
                    Text("Map data © OpenStreetMap contributors. Weather: Apple Weather or Open-Meteo. Sun positions are calculated on the phone.")
                        .font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
            .font(StyleE.serif(15))
            .tint(Color(StyleE.ink))
            .scrollContentBackground(.hidden)
            .background(Color(StyleE.sheet).ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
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
