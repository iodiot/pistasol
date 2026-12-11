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

@Test func filters() {
    var indoor = courtAt("i", club: nil, lon: 2.1, lat: 41.4); indoor.indoor = true
    var covered = courtAt("c", club: nil, lon: 2.1, lat: 41.4); covered.covered = true
    var lit = courtAt("l", club: nil, lon: 2.1, lat: 41.4); lit.lit = true; lit.access = "yes"
    var dark = courtAt("d", club: nil, lon: 2.1, lat: 41.4); dark.lit = false; dark.access = "private"
    let unknown = courtAt("u", club: nil, lon: 2.1, lat: 41.4)
    let all = [indoor, covered, lit, dark, unknown]
    #expect(filterCourts(all, outdoorOnly: true, litOnly: false, publicOnly: false).map(\.id) == ["l", "d", "u"])
    #expect(filterCourts(all, outdoorOnly: false, litOnly: true, publicOnly: false).map(\.id) == ["l"])
    #expect(filterCourts(all, outdoorOnly: false, litOnly: false, publicOnly: true).map(\.id) == ["i", "c", "l", "u"])
    #expect(filterCourts(all, outdoorOnly: false, litOnly: false, publicOnly: false).count == 5)
}

@Test func nearbyOriginFallsBackToTheMapOutsideTheCity() {
    let user = GeoPoint(lon: -3.70, lat: 40.42)            // Madrid
    let centre = GeoPoint(lon: 2.17, lat: 41.39)
    let bbox = [1.99, 41.27, 2.29, 41.52]
    #expect(nearbyOrigin(user: user, mapCentre: centre, bbox: bbox) == centre)
    let inside = GeoPoint(lon: 2.16, lat: 41.38)
    #expect(nearbyOrigin(user: inside, mapCentre: centre, bbox: bbox) == inside)
    #expect(nearbyOrigin(user: nil, mapCentre: centre, bbox: bbox) == centre)
}

@Test func forgivingSpellings() {
    let bela = [club("b1", "Bela Padel Center", lon: 2.12, lat: 41.34)]
    let k = [courtAt("kb", club: "b1", lon: 2.12, lat: 41.34)]
    #expect(searchClubsAndCourts("bella paddle", clubs: bela, courts: k).first?.clubID == "b1")
    #expect(searchClubsAndCourts("Paddel", clubs: bela, courts: k).first?.clubID == "b1")
    #expect(searchClubsAndCourts("pádel center", clubs: bela, courts: k).first?.clubID == "b1")
    #expect(searchClubsAndCourts("tennis", clubs: bela, courts: k).isEmpty)
}

// MARK: other names people know a club by

let knownAs: [Club] = {
    var montjuic = club("m", "Club Natació Montjuïc", lon: 2.145, lat: 41.362)
    montjuic.aliases = ["Let's Pàdel"]
    var park = club("p", nil, lon: 2.215, lat: 41.406, address: "Carrer de Llull 1")
    park.aliases = ["Parc de Diagonal Mar"]
    return [montjuic, park]
}()
let knownAsCourts = [courtAt("km", club: "m", lon: 2.145, lat: 41.362), courtAt("kp", club: "p", lon: 2.215, lat: 41.406)]

@Test func anAliasFindsTheClubAndLeadsTheHit() throws {
    let hit = try #require(searchClubsAndCourts("lets padel", clubs: knownAs, courts: knownAsCourts).first)
    #expect(hit.clubID == "m" && hit.title == "Let's Pàdel" && hit.subtitle == "Club Natació Montjuïc")
}

@Test func theClubsOwnNameStillLeadsWhenItMatches() throws {
    let hit = try #require(searchClubsAndCourts("natacio", clubs: knownAs, courts: knownAsCourts).first)
    #expect(hit.title == "Club Natació Montjuïc" && hit.subtitle == "")
}

@Test func anUnnamedClubIsFoundByThePlaceItIsIn() throws {
    let hit = try #require(searchClubsAndCourts("diagonal mar", clubs: knownAs, courts: knownAsCourts).first)
    #expect(hit.clubID == "p" && hit.title == "Padel court" && hit.subtitle == "Parc de Diagonal Mar")
}

@Test func punctuationInNamesDoesNotGetInTheWay() {
    var school = club("s", "Col·legi Xaloc", lon: 2.119, lat: 41.355)
    school.aliases = []
    #expect(searchClubsAndCourts("colegi xaloc", clubs: [school], courts: [courtAt("ks", club: "s", lon: 2.119, lat: 41.355)])
        .first?.clubID == "s")
}

// MARK: words and abbreviations

let catalanClubs: [Club] = [
    club("cn", "Club Natació Montjuïc", lon: 2.145, lat: 41.362),
    club("cem", "Complex Esportiu Muncipal Maresme", lon: 2.213, lat: 41.412),
    club("rst", "Reial Societat de Tennis Pompeia", lon: 2.146, lat: 41.368),
    club("ct", "Club Tennis Barcino", lon: 2.139, lat: 41.410),
]
let catalanCourts = catalanClubs.map { courtAt("k-\($0.id)", club: $0.id, lon: $0.center.lon, lat: $0.center.lat) }

func firstHit(_ q: String) -> String? { searchClubsAndCourts(q, clubs: catalanClubs, courts: catalanCourts).first?.clubID }

@Test func abbreviationsFindTheClub() {
    #expect(firstHit("CN Montjuic") == "cn")
    #expect(firstHit("cn montjuïc") == "cn")
    #expect(firstHit("CEM Maresme") == "cem")
    #expect(firstHit("RST Pompeia") == "rst")        // "de" is skipped when spelling out the initials
    #expect(firstHit("ct barcino") == "ct")
}

@Test func wordsMatchInAnyOrderAndByTheirStart() {
    #expect(firstHit("montjuic natacio") == "cn")
    #expect(firstHit("natac montj") == "cn")
    #expect(firstHit("tenis pompeia") == "rst")       // one n or two
    #expect(firstHit("pompeia") == "rst")
}

@Test func aWordThatMatchesNothingKeepsTheClubOut() {
    #expect(firstHit("montjuic barcino") == nil)
    #expect(firstHit("cx montjuic") == nil)
}

@Test func residentsCourtsArePrivate() {
    func withAccess(_ access: String?) -> Court {
        var c = court(bearing: 90)
        c.access = access
        return c
    }
    #expect(["private", "residents", "no"].allSatisfy { withAccess($0).isPrivate })
    #expect([nil, "yes", "customers", "members"].allSatisfy { !withAccess($0).isPrivate })
    // "public only" leaves out all of them, and the clubs' members-only courts
    let all = [nil, "yes", "private", "residents", "no", "members"].map(withAccess)
    #expect(filterCourts(all, outdoorOnly: false, litOnly: false, publicOnly: true).map(\.access) == [nil, "yes"])
}

@Test func wordsRunTogetherByAnApostropheOrANumberAreFoundApart() {
    let names = ["Centre Municipal de Tennis de la Vall d'Hebron", "Pàdel Indoor L'Hospitalet",
                 "Poliesportiu Municipal l'Espanya Industrial", "7Padel", "Let's Pàdel"]
    let cs = names.enumerated().map { club("n\($0.offset)", $0.element, lon: 2.1, lat: 41.4) }
    let ks = cs.map { courtAt("k" + $0.id, club: $0.id, lon: 2.1, lat: 41.4) }
    func found(_ q: String) -> [String?] { searchClubsAndCourts(q, clubs: cs, courts: ks).map(\.clubID) }
    #expect(found("vall hebron") == ["n0"])
    #expect(found("padel hospitalet") == ["n1"])
    #expect(found("poliesportiu espanya industrial") == ["n2"])
    #expect(found("7 padel") == ["n3"])
    #expect(found("lets padel") == ["n4"])
    #expect(found("l'hospitalet") == ["n1"])
}
