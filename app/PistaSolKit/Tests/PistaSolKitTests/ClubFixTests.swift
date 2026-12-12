import Testing
@testable import PistaSolKit

private func theClub() -> Club {
    Club(id: "way/1", name: "Club Padel Artós", center: origin, address: nil, phone: nil, website: nil,
         openingHours: nil, playtomicURL: nil, note: nil, verified: false, aliases: [], courtsTotal: 3)
}
private func court(_ n: String, club: String? = "way/1") -> Court {
    var c = openCourt(bearing: 139)
    c.id = "way/8\(n)"; c.clubID = club; c.number = n
    return c
}
private func fixes() -> ClubFix {
    ClubFix(opened: court("2"), among: [court("10"), court("2"), court("1"), court("5", club: "way/9")], club: theClub(), onSite: [])
}

@Test func theClubsCourtsAreThereInTheOrderOfTheirNumbersWithTheOpenedOnePicked() {
    let all = fixes()
    #expect(all.courts.map(\.number) == ["1", "2", "10"])   // not the court of another club
    #expect(all.court.number == "2")
    #expect(all.letters.isEmpty && !all.isWorthSending)
}

@Test func aCourtOfNoClubIsAlone() {
    let all = ClubFix(opened: court("2", club: nil), among: [court("2", club: nil), court("3", club: nil)], club: nil, onSite: [])
    #expect(all.courts.map(\.number) == ["2"])
}

@Test func severalCourtsAreFixedInOneGoEachWithItsOwnLetter() {
    var all = fixes()
    all.court.number = "3"
    all.pick("way/81")
    #expect(all.court.number == "1")
    all.court.number = "2"
    all.pick("way/810")                                     // looked at, not changed
    #expect(all.letters.map(\.courtID) == ["way/81", "way/82"])
    #expect(all.letters.map(\.summary) == ["number: 1 → 2", "number: 2 → 3"])
    all.pick("way/82")
    #expect(all.court.number == "3")                        // what was typed is still there
}

@Test func whatIsSaidOfTheClubGoesOnceWithTheOpenedCourt() {
    var all = fixes()
    all.pick("way/81")
    all.court.number = "7"
    all.club.phone = "+34 600 00 00 00"
    all.club.comment = "The numbers are on the doors"
    #expect(all.letters.map(\.courtID) == ["way/81", "way/82"])
    #expect(all.letters.map { $0.changes.contains { $0.about == .club } } == [false, true])
    #expect(all.letters.map(\.comment) == ["", "The numbers are on the doors"])
}

@Test func pickingACourtThatIsNotTheClubsChangesNothing() {
    var all = fixes()
    all.pick("way/85")
    #expect(all.court.number == "2")
}
