import SwiftUI

/// Language and About.
struct SettingsSheet: View {
    @Binding var language: AppLanguage
    @Environment(\.dismiss) private var dismiss

    private static let website = URL(string: "https://iodiot.github.io/pistasol/")!

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }

    var body: some View {
        NavigationStack {
            List {
                Section("Language") {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            language = lang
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
                Section("About") {
                    LabeledContent("Version", value: version)
                    LabeledContent("Build", value: build)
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
            .background(Color(StyleE.sheet))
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
    @State private var show = false

    var body: some View {
        Button { show = true } label: {
            Image(systemName: "gearshape.fill").font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(StyleE.sheetText))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color(StyleE.sheet).opacity(0.96)))
                .shadow(color: .black.opacity(0.1), radius: 4, y: 1)
        }
        .accessibilityLabel("Settings")
        .sheet(isPresented: $show) { SettingsSheet(language: $language).presentationDetents([.large]) }
    }
}
