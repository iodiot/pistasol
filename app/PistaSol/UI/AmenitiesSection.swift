import PistaSolKit
import SwiftUI

/// Icon, name and group for every amenity kind the pack can hold.
enum AmenityStyle {
    enum Group { case atClub, gettingThere, around }

    static let all: [String: (icon: String, name: String, group: Group)] = [
        "showers": ("shower.fill", "Showers", .atClub),
        "changing_rooms": ("hanger", "Changing rooms", .atClub),
        "lockers": ("lock.fill", "Lockers", .atClub),
        "cafe_on_site": ("cup.and.saucer.fill", "Café", .atClub),
        "racket_rental": ("tennis.racket", "Racket rental", .atClub),
        "parking_on_site": ("parkingsign.circle.fill", "Club parking", .atClub),
        "metro": ("tram.fill.tunnel", "Metro", .gettingThere),
        "bus": ("bus.fill", "Bus", .gettingThere),
        "tram": ("tram.fill", "Tram", .gettingThere),
        "rail": ("train.side.front.car", "Train", .gettingThere),
        "bicing": ("bicycle.circle.fill", "Bicing", .gettingThere),
        "car_parking": ("car.fill", "Car parking", .gettingThere),
        "bike_parking": ("bicycle", "Bike parking", .gettingThere),
        "cafe": ("cup.and.saucer", "Cafés", .around),
        "restaurant": ("fork.knife", "Restaurants", .around),
        "bar": ("wineglass", "Bars", .around),
        "drinking_water": ("drop.fill", "Drinking water", .around),
        "toilets": ("toilet", "Toilets", .around),
        "fitness": ("dumbbell.fill", "Gyms", .around),
        "ev_charging": ("bolt.car", "EV charging", .around),
        "sports_shop": ("bag.fill", "Sports shops", .around),
    ]

    /// On-site first, then getting there (nearest first), then around (nearest first).
    static func ordered(_ amenities: [Amenity]) -> [Amenity] {
        func rank(_ a: Amenity) -> Int {
            guard let s = all[a.kind] else { return 9 }
            return a.source == "override" ? 0 : s.group == .gettingThere ? 1 : 2
        }
        return amenities.filter { all[$0.kind] != nil && ($0.source == "override") == (all[$0.kind]!.group == .atClub) }
            .sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.nearestM < $1.nearestM }
    }
}

/// Compact row of amenity icons for the card.
struct AmenityIconsRow: View {
    let amenities: [Amenity]

    var body: some View {
        let items = AmenityStyle.ordered(amenities)
        let onSite = items.filter { AmenityStyle.all[$0.kind]!.group == .atClub }
        let near = items.filter { AmenityStyle.all[$0.kind]!.group != .atClub }
        if !items.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if !onSite.isEmpty {
                        caption("At the club")
                        ForEach(onSite, id: \.kind) { icon($0) }
                    }
                    if !near.isEmpty {
                        caption("Nearby").padding(.leading, onSite.isEmpty ? 0 : 8)
                        ForEach(near, id: \.kind) { icon($0) }
                    }
                }
            }
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(StyleE.serif(11, italic: true)).foregroundStyle(Color(StyleE.secondaryText))
            .fixedSize()
    }

    private func icon(_ a: Amenity) -> some View {
        let style = AmenityStyle.all[a.kind]!
        return Image(systemName: style.icon)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(style.group == .atClub ? Color(StyleE.sheet) : Color(StyleE.sheetText))
            .frame(width: 32, height: 32)
            .background(Circle().fill(style.group == .atClub ? Color(StyleE.ink) : Color(StyleE.land)))
            .accessibilityLabel(Text(loc(style.name)))
    }
}

/// At the club / Getting there / Within 150 m, as icons with names and distances. Hidden when empty.
struct AmenitiesSection: View {
    let amenities: [Amenity]

    var body: some View {
        let items = AmenityStyle.ordered(amenities)
        let onSite = items.filter { AmenityStyle.all[$0.kind]!.group == .atClub }
        let travel = items.filter { AmenityStyle.all[$0.kind]!.group == .gettingThere }
        let near = items.filter { AmenityStyle.all[$0.kind]!.group == .around }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if !onSite.isEmpty { group("At the club", onSite, detail: { _ in nil }) }
                if !travel.isEmpty { group("Getting there", travel, detail: { "\(Int($0.nearestM)) m" }) }
                if !near.isEmpty { group("Within 150 m", near, detail: { $0.count > 1 ? "×\($0.count)" : "\(Int($0.nearestM)) m" }) }
            }
        }
    }

    private func group(_ title: LocalizedStringKey, _ items: [Amenity], detail: @escaping (Amenity) -> String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(StyleE.serif(13, bold: true))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(items, id: \.kind) { a in
                    let style = AmenityStyle.all[a.kind]!
                    HStack(spacing: 6) {
                        Image(systemName: style.icon).font(.system(size: 13, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .foregroundStyle(style.group == .atClub ? Color(StyleE.sheet) : Color(StyleE.sheetText))
                            .background(Circle().fill(style.group == .atClub ? Color(StyleE.ink) : Color(StyleE.land)))
                        Text(loc(style.name)).font(StyleE.serif(12)).lineLimit(1)
                        if let d = detail(a) {
                            Text(d).font(StyleE.serif(11)).foregroundStyle(Color(StyleE.secondaryText))
                        }
                    }
                }
            }
        }
    }
}
