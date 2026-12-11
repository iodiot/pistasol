import PistaSolKit
import SwiftUI

/// Map filters menu (ink button above the locate button).
struct FiltersButton: View {
    @Bindable var model: AppModel
    /// Inside a group that draws the background.
    var plain = false

    var body: some View {
        Menu {
            Toggle("Outdoor only", isOn: $model.outdoorOnly)
            Toggle("Lit only", isOn: $model.litOnly)
            Toggle("Public only", isOn: $model.publicOnly)
        } label: {
            MapControlIcon(systemName: model.filtersActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease",
                           plain: plain)
        }
        .accessibilityLabel("Filters")
    }
}

/// How big every control over the map is: the search and city, the time, the tools, the locate button.
let mapControlSize: CGFloat = 44

/// A light round map button; plain inside a group that draws its own background.
struct MapControlIcon: View {
    let systemName: String
    var plain = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color(StyleE.sheetText))
            .frame(width: mapControlSize, height: mapControlSize)
            .contentShape(Rectangle())
            .background(Circle().fill(Color(StyleE.sheet).opacity(plain ? 0 : 0.96)))
            .shadow(color: .black.opacity(plain ? 0 : 0.08), radius: 4, y: 1)
    }
}

/// Looks a dynamic key up in the string catalog (for texts built from data, like amenity kinds and toasts).
func loc(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// The court sheet's line: the court's number at its club, when known, before its facts.
func numberedFactsLine(_ court: Court) -> String {
    guard let n = court.number else { return factsLine(court) }
    let number = court.numberEstimated ? String(localized: "Court \(n) (approx.)", bundle: .app)
                                       : String(localized: "Court \(n)", bundle: .app)
    return number + " · " + factsLine(court)
}

/// The club's own count of its courts, when the map shows fewer (courts inside a hall do not show on the photo).
func clubCourtsLine(_ club: Club?, onMap: Int) -> String? {
    guard let total = club?.courtsTotal, total > onMap else { return nil }
    if let roof = club?.courtsUnderRoof, roof > 0 {
        return String(localized: "Courts at the club: \(total) (\(roof) under a roof)", bundle: .app)
    }
    return String(localized: "Courts at the club: \(total)", bundle: .app)
}

/// Under a roof or which way the court faces, and whether it is private.
func factsLine(_ court: Court) -> String {
    court.isPrivate ? placeLine(court) + " · " + String(localized: "Private", bundle: .app) : placeLine(court)
}

/// Localised version of PistaSolKit's English courtFactsLine.
private func placeLine(_ court: Court) -> String {
    if court.indoor == true { return String(localized: "Indoor", bundle: .app) }
    if court.covered == true { return String(localized: "Covered", bundle: .app) }
    guard court.hasReliableOrientation, let bearing = court.bearingDeg else { return String(localized: "Orientation unknown", bundle: .app) }
    let deg = Int(bearing.rounded())
    let compass = compassName(bearing)
    return String(localized: "Outdoor · faces \(deg)° \(compass)", bundle: .app)
}
