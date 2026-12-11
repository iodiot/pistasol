import PistaSolKit
import SwiftUI

/// The first launch: no city is on the phone yet. The person picks one and its courts and map download; after that
/// they update themselves.
struct FirstCityView: View {
    @Environment(CityStore.self) private var cities

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content.padding(.vertical, 20) }
        }
        .frame(maxWidth: .infinity)
        .background(Color(StyleE.sheet).ignoresSafeArea())
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Image("Logo").resizable().frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                .accessibilityHidden(true)
            Text(verbatim: "Pista Sol").font(StyleE.serif(40, bold: true)).foregroundStyle(Color(StyleE.ink))
            Text("Choose a city. Its courts and map download once and then keep themselves up to date.")
                .font(StyleE.serif(17)).foregroundStyle(Color(StyleE.sheetText))
                .fixedSize(horizontal: false, vertical: true)
            if cities.indexIsFresh {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(byCountry(cities.index.usable)) { country in
                        VStack(alignment: .leading, spacing: 10) {
                            if let code = country.code { CountryHeader(code: code) }
                            ForEach(country.cities) { entry in row(entry) }
                        }
                    }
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
            help
        }
        .padding(.bottom, 12)
        .padding(.horizontal, 28)
        .frame(maxWidth: 520, maxHeight: .infinity)
    }

    /// The courts are only as right as what people tell.
    private var help: some View {
        HStack(spacing: 12) {
            Image(systemName: "wrench.adjustable.fill").font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(StyleE.sheetText))
                .frame(width: 32, height: 32).background(Circle().fill(Color(StyleE.land)))
            Text("You can always help: tap the wrench on a court and tell what is wrong.")
                .font(StyleE.serif(14)).foregroundStyle(Color(StyleE.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ entry: CityEntry) -> some View {
        let progress = cities.progress[entry.id]
        let size = entry.sizeText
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

/// A country's flag and name, over its cities.
struct CountryHeader: View {
    let code: String
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 8) {
            if let flag = countryFlag(code) { Text(verbatim: flag).font(.system(size: 18)).accessibilityHidden(true) }
            Text(verbatim: countryName(code, locale: locale)).font(StyleE.serif(15, bold: true))
                .foregroundStyle(Color(StyleE.secondaryText))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
