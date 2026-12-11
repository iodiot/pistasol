import PistaSolKit
import SwiftUI

/// Search by name or address, plus the courts nearest to you (or to the map centre without location).
struct SearchSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section(usesUser ? LocalizedStringKey("Near you") : LocalizedStringKey("Near the map centre")) {
                        ForEach(nearby, id: \.court.id) { row in
                            Button { open(row.court) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(title(row.court)).font(StyleE.serif(15, bold: true))
                                        Text(factsLine(row.court)).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                                    }
                                    Spacer()
                                    Text(distance(row.distanceM)).font(StyleE.serif(13)).foregroundStyle(Color(StyleE.secondaryText))
                                }
                            }
                        }
                    }
                } else {
                    let hits = searchClubsAndCourts(query, clubs: model.clubs, courts: model.courts)
                    if hits.isEmpty {
                        Text("No courts found").font(StyleE.serif(14, italic: true)).foregroundStyle(Color(StyleE.secondaryText))
                    }
                    ForEach(hits, id: \.courtID) { hit in
                        Button { if let c = model.courts.first(where: { $0.id == hit.courtID }) { open(c) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                // the name searched for (another name of the club leads, its own beneath); an unnamed
                                // club is a padel court, in the app's language
                                let named = hit.clubID.flatMap { id in model.clubs.first { $0.id == id }?.name } != nil
                                Text(named ? hit.title : String(localized: "Padel court", bundle: .app)).font(StyleE.serif(15, bold: true))
                                if !hit.subtitle.isEmpty {
                                    Text(hit.subtitle).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .listRowBackground(Color.white)
            .background(Color(StyleE.sheet).ignoresSafeArea())
            .foregroundStyle(Color(StyleE.sheetText))
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Club or address")
            .navigationTitle("Find a court")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
        }
        .presentationBackground(Color(StyleE.sheet))
        .preferredColorScheme(.light)
    }

    private var usesUser: Bool {
        guard let c = model.location.location else { return false }
        return model.isInsideCity(GeoPoint(lon: c.longitude, lat: c.latitude))
    }

    private var nearby: [(court: Court, distanceM: Double)] {
        let user = model.location.location.map { GeoPoint(lon: $0.longitude, lat: $0.latitude) }
        let origin = nearbyOrigin(user: user, mapCentre: model.mapCentre, bbox: model.pack.manifest.bbox)
        return nearbyCourts(from: origin, courts: model.courts)
    }

    private func title(_ c: Court) -> String { model.club(for: c)?.name ?? String(localized: "Padel court", bundle: .app) }

    private func distance(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 10).rounded() * 10)) m" : String(format: "%.1f km", m / 1000)
    }

    private func open(_ court: Court) {
        model.flyZoom = 16.5
        model.flyTo = court.center
        model.selectedCourtID = court.id
        dismiss()
    }
}

extension View {
    /// Search over the whole screen, its cream filling every corner; on the iPhone Duo (`system`) a system sheet, which
    /// the system places clear of the fold. (Elsewhere a sheet's round bottom corners cut the list.)
    func searchCover(isPresented: Binding<Bool>, system: Bool, model: AppModel) -> some View {
        sheet(isPresented: Binding(get: { isPresented.wrappedValue && system }, set: { isPresented.wrappedValue = $0 })) {
            SearchSheet(model: model)
        }
        .fullScreenCover(isPresented: Binding(get: { isPresented.wrappedValue && !system }, set: { isPresented.wrappedValue = $0 })) {
            SearchSheet(model: model)
        }
    }
}
