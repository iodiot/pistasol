import PistaSolKit
import SwiftUI

/// The first launch: no city is on the phone yet. The person picks one and its courts and map download; after that
/// they update themselves.
struct FirstCityView: View {
    @Environment(CityStore.self) private var cities

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text(verbatim: "Pista Sol").font(StyleE.serif(40, bold: true)).foregroundStyle(Color(StyleE.ink))
            Text("Choose a city. Its courts and map download once and then keep themselves up to date.")
                .font(StyleE.serif(17)).foregroundStyle(Color(StyleE.sheetText))
                .fixedSize(horizontal: false, vertical: true)
            if cities.indexIsFresh {
                VStack(spacing: 12) {
                    ForEach(cities.index.usable) { entry in row(entry) }
                }
                .padding(.top, 8)
            } else if cities.indexFailed {
                Text("No connection. Connect to the internet to download a city.")
                    .font(StyleE.serif(15)).foregroundStyle(Color(StyleE.secondaryText))
                Button {
                    Task { await cities.start(force: true) }
                } label: {
                    Text("Try again").font(StyleE.serif(17, bold: true)).padding(.horizontal, 22).padding(.vertical, 12)
                        .background(Capsule().fill(Color(StyleE.ink))).foregroundStyle(.white)
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading the cities…").font(StyleE.serif(15)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: 520, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background(Color(StyleE.sheet).ignoresSafeArea())
    }

    private func row(_ entry: CityEntry) -> some View {
        let progress = cities.progress[entry.id]
        let size = ByteCountFormatter.string(fromByteCount: Int64(entry.totalBytes), countStyle: .file)
        return Button {
            Task { await cities.download(entry, thenShow: true) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(entry.name).font(StyleE.serif(20, bold: true)).foregroundStyle(Color(StyleE.ink))
                    Spacer()
                    if progress == nil {
                        Label(size, systemImage: "arrow.down.circle").font(StyleE.serif(15))
                            .foregroundStyle(Color(StyleE.secondaryText))
                    }
                }
                if let progress {
                    ProgressView(value: progress).tint(Color(StyleE.ink))
                } else if cities.failed == entry.id {
                    Text("Download failed. Try again.").font(StyleE.serif(14)).foregroundStyle(.red)
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(.white))
        }
        .buttonStyle(.plain)
        // one download at a time; the rows keep their colour while it runs
        .allowsHitTesting(cities.progress.isEmpty)
    }
}
