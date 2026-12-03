import PistaSolKit
import SwiftUI

/// Getting there / Around / At the club. Hidden entirely when there is nothing to show.
struct AmenitiesSection: View {
    let amenities: [Amenity]

    private static let gettingThere = ["metro": "Metro", "bus": "Bus", "tram": "Tram", "rail": "Train", "bicing": "Bicing",
                                       "car_parking": "Car parking", "bike_parking": "Bike parking"]
    private static let around = ["cafe": "Cafés", "restaurant": "Restaurants", "bar": "Bars", "drinking_water": "Drinking water",
                                 "toilets": "Toilets", "fitness": "Gyms", "ev_charging": "EV charging", "sports_shop": "Sports shops"]
    private static let atClub = ["showers": "Showers", "lockers": "Lockers", "changing_rooms": "Changing rooms",
                                 "racket_rental": "Racket rental", "cafe_on_site": "Café"]

    var body: some View {
        let onSite = amenities.filter { $0.source == "override" && Self.atClub[$0.kind] != nil }
        let travel = amenities.filter { $0.source == "osm" && Self.gettingThere[$0.kind] != nil }
        let near = amenities.filter { $0.source == "osm" && Self.around[$0.kind] != nil }
        if !(onSite.isEmpty && travel.isEmpty && near.isEmpty) {
            VStack(alignment: .leading, spacing: 10) {
                if !onSite.isEmpty {
                    group("At the club", onSite.map { loc(Self.atClub[$0.kind]!) }.joined(separator: " · "))
                }
                if !travel.isEmpty {
                    group("Getting there", travel.map { "\(loc(Self.gettingThere[$0.kind]!)) \(Int($0.nearestM)) m" }.joined(separator: " · "))
                }
                if !near.isEmpty {
                    group("Within 150 m", near.map { "\(loc(Self.around[$0.kind]!)) \($0.count)" }.joined(separator: " · "))
                }
            }
        }
    }

    private func group(_ title: LocalizedStringKey, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(StyleE.serif(13, bold: true))
            Text(text).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
        }
    }
}
