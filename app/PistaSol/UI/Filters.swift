import PistaSolKit
import SwiftUI

/// Map filters menu (ink button above the locate button).
struct FiltersButton: View {
    @Bindable var model: AppModel

    var body: some View {
        Menu {
            Toggle("Outdoor only", isOn: $model.outdoorOnly)
            Toggle("Lit only", isOn: $model.litOnly)
            Toggle("Public only", isOn: $model.publicOnly)
        } label: {
            MapControlIcon(systemName: model.filtersActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        }
        .accessibilityLabel("Filters")
    }
}

/// One icon in the map controls group.
struct MapControlIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color(StyleE.ink))
            .frame(width: 46, height: 44)
            .contentShape(Rectangle())
    }
}

/// Map controls stacked in one rounded group at the top trailing corner, as Apple Maps does.
struct MapControls<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.offset) { i, view in
                    if i > 0 { Divider().frame(width: 30) }
                    view
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(StyleE.sheet).opacity(0.97)))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

/// Looks a dynamic key up in the string catalog (for texts built from data, like amenity kinds and toasts).
func loc(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// Localised version of PistaSolKit's English courtFactsLine.
func factsLine(_ court: Court) -> String {
    if court.indoor == true { return String(localized: "Indoor", bundle: .app) }
    if court.covered == true { return String(localized: "Covered", bundle: .app) }
    guard court.hasReliableOrientation, let bearing = court.bearingDeg else { return String(localized: "Orientation unknown", bundle: .app) }
    let deg = Int(bearing.rounded())
    let compass = compassName(bearing)
    return String(localized: "Outdoor · faces \(deg)° \(compass)", bundle: .app)
}
