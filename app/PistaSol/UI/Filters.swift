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
            Image(systemName: model.filtersActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(StyleE.sheet))
                .frame(width: 46, height: 46)
                .background(Circle().fill(Color(StyleE.ink)))
                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
        }
        .accessibilityLabel("Filters")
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
