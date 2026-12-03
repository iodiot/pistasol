import Foundation
import Testing
@testable import PistaSolKit

func club(_ id: String, _ name: String?, lon: Double, lat: Double, address: String? = nil) -> Club {
    Club(id: id, name: name, center: GeoPoint(lon: lon, lat: lat), address: address, phone: nil, website: nil,
         openingHours: nil, playtomicURL: nil, note: nil, verified: false)
}

func courtAt(_ id: String, club: String?, lon: Double, lat: Double) -> Court {
    var c = court(bearing: 0)
    c.id = id; c.clubID = club; c.center = GeoPoint(lon: lon, lat: lat)
    return c
}

let clubs = [club("c1", "Club Padel Artós", lon: 2.13, lat: 41.39),
             club("c2", "Padel Art Center", lon: 2.16, lat: 41.40, address: "Carrer de Balmes 10"),
             club("c3", nil, lon: 2.18, lat: 41.41, address: "Passeig Marítim 3")]
let courts = [courtAt("k1", club: "c1", lon: 2.13, lat: 41.39), courtAt("k2", club: "c1", lon: 2.1301, lat: 41.39),
              courtAt("k3", club: "c2", lon: 2.16, lat: 41.40), courtAt("k4", club: "c3", lon: 2.18, lat: 41.41)]

@Test func accentInsensitiveSearch() {
    let hits = searchClubsAndCourts("artos", clubs: clubs, courts: courts)
    #expect(hits.first?.clubID == "c1")
}

@Test func prefixMatchesComeFirst() {
    let hits = searchClubsAndCourts("pad", clubs: clubs, courts: courts)
    #expect(hits.map(\.clubID) == ["c2", "c1"])   // "Padel Art Center" starts with it, "Club Padel Artós" contains it
}

@Test func addressSearchAndUnnamedTitle() {
    let hits = searchClubsAndCourts("maritim", clubs: clubs, courts: courts)
    #expect(hits.count == 1 && hits[0].title == "Padel court" && hits[0].subtitle == "Passeig Marítim 3")
}

@Test func emptyQueryHasNoHits() {
    #expect(searchClubsAndCourts("  ", clubs: clubs, courts: courts).isEmpty)
}

@Test func nearbyOneRowPerClubSortedByDistance() {
    let rows = nearbyCourts(from: GeoPoint(lon: 2.1302, lat: 41.39), courts: courts)
    #expect(rows.map(\.court.clubID) == ["c1", "c2", "c3"])
    #expect(rows[0].distanceM < 50)
}
