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
    /// The club's icons and then the ones nearby on one line with no captions: their colours tell them apart.
    var oneLine = false

    var body: some View {
        let items = AmenityStyle.ordered(amenities)
        let onSite = items.filter { AmenityStyle.all[$0.kind]!.group == .atClub }
        let near = items.filter { AmenityStyle.all[$0.kind]!.group != .atClub }
        if oneLine {
            if !items.isEmpty { HStack(spacing: 5) { ForEach(Array((onSite + near).prefix(12)), id: \.kind) { icon($0) } } }
        } else if !items.isEmpty {
            // one line per group, the icons starting just after the longest caption shown, so both lines line up
            // without a wide gap after a short caption; a group with nothing in it is left out
            Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 6) {
                if !onSite.isEmpty { row("At the club", onSite) }
                // the card keeps to one line here; the full list is in the expanded card
                if !near.isEmpty { row("Nearby", Array(near.prefix(7))) }
            }
        }
    }

    private func row(_ title: LocalizedStringKey, _ items: [Amenity]) -> some View {
        GridRow {
            caption(title).frame(height: 30, alignment: .leading)
            FlowLayout(spacing: 5, lineSpacing: 5) {
                ForEach(items, id: \.kind) { icon($0) }
            }
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(StyleE.serif(11, italic: true)).foregroundStyle(Color(StyleE.secondaryText))
            .lineLimit(2).minimumScaleFactor(0.85)
    }

    private func icon(_ a: Amenity) -> some View {
        let style = AmenityStyle.all[a.kind]!
        return Image(systemName: style.icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(style.group == .atClub ? Color(StyleE.sheet) : Color(StyleE.sheetText))
            .frame(width: 30, height: 30)
            .background(Circle().fill(style.group == .atClub ? Color(StyleE.ink) : Color(StyleE.land)))
            .accessibilityLabel(Text(loc(style.name)))
    }
}

/// Lays children out left to right and starts a new line when the next one does not fit; items in a line are centred vertically.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    private func lines(_ subviews: Subviews, width: CGFloat) -> [[(Int, CGSize)]] {
        var result: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                result.append([])
                x = 0
            }
            result[result.count - 1].append((i, size))
            x += size.width + spacing
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let ls = lines(subviews, width: width)
        let height = ls.reduce(0) { $0 + ($1.map(\.1.height).max() ?? 0) } + lineSpacing * CGFloat(max(ls.count - 1, 0))
        let used = ls.map { line in line.reduce(0) { $0 + $1.1.width } + spacing * CGFloat(max(line.count - 1, 0)) }.max() ?? 0
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(subviews, width: bounds.width) {
            let h = line.map(\.1.height).max() ?? 0
            var x = bounds.minX
            for (i, size) in line {
                subviews[i].place(at: CGPoint(x: x, y: y + (h - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += h + lineSpacing
        }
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
