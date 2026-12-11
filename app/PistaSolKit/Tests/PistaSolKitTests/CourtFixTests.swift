import CloudKit
import Foundation
import Testing
@testable import PistaSolKit

private func theClub() -> Club {
    Club(id: "way/1", name: "Club Padel Artós", center: origin, address: nil, phone: "+34 932 00 00 00", website: nil,
         openingHours: "Mo-Su 08:00-22:00", playtomicURL: nil, note: nil, verified: false, aliases: [], courtsTotal: 11)
}
private func theCourt() -> Court {
    var c = openCourt(bearing: 139)
    c.id = "way/8"; c.clubID = "way/1"; c.number = "8"
    return c
}
private func theFix() -> CourtFix { CourtFix(court: theCourt(), club: theClub(), onSite: ["cafe_on_site"]) }

@Test func aFixStartsAsWhatTheAppKnows() {
    let fix = theFix()
    #expect(fix.number == "8" && fix.bearingDeg == 139 && fix.place == .openAir && !fix.isPrivate)
    #expect(fix.name == "Club Padel Artós" && fix.courtsTotal == "11" && fix.website == "")
    #expect(fix.onSite == ["cafe_on_site": true])     // what is not known is left out
    #expect(fix.changes.isEmpty)
}

@Test func aFixHoldsOnlyWhatWasChanged() {
    var fix = theFix()
    fix.number = " 5 "
    fix.bearingDeg = 49.6
    fix.place = .underRoof
    fix.isPrivate = true
    fix.phone = ""
    fix.courtsTotal = "12"
    fix.onSite["showers"] = true
    fix.onSite["cafe_on_site"] = false
    #expect(fix.changes == [
        .init(about: .court, field: "number", from: .text("8"), to: .text("5")),
        .init(about: .court, field: "bearing_deg", from: .number(139), to: .number(50)),
        .init(about: .court, field: "covered", from: .flag(false), to: .flag(true)),
        .init(about: .court, field: "access", from: .none, to: .text("private")),
        .init(about: .club, field: "phone", from: .text("+34 932 00 00 00"), to: .none),
        .init(about: .club, field: "courts_total", from: .number(11), to: .number(12)),
        .init(about: .club, field: "cafe_on_site", from: .flag(true), to: .flag(false)),
        .init(about: .club, field: "showers", from: .none, to: .flag(true)),
    ])
}

@Test func aFixSaysInWordsWhatWasChanged() {
    var fix = theFix()
    fix.number = "5"
    fix.onSite["showers"] = true
    #expect(fix.summary == "number: 8 → 5\nshowers: not known → yes")
}

@Test func typingSomethingAndTakingItBackIsNoChange() {
    var fix = theFix()
    fix.name += " "
    fix.onSite["lockers"] = true
    fix.onSite["lockers"] = nil
    fix.bearingDeg = 139.2
    #expect(fix.changes.isEmpty && !fix.isWorthSending)
    fix.comment = "The gate is on the other side"
    #expect(fix.changes.isEmpty && fix.isWorthSending)
}

@Test func aCourtThatIsNotThereOrWasMoved() {
    var fix = theFix()
    fix.notThere = true
    fix.center = proj.unproject(LocalPoint(x: 30, y: 0))
    #expect(fix.changes.map(\.field) == ["hide", "lon"])       // only the east-west place moved
    var nudged = theFix()
    nudged.center = proj.unproject(LocalPoint(x: 0.2, y: 0.2)) // a tremble of the finger is not a move
    #expect(nudged.changes.isEmpty)
}

@Test func theReportCarriesWhatAFixNeeds() throws {
    var fix = theFix()
    fix.number = "5"
    fix.onSite["showers"] = true
    fix.comment = "Ask \"Pau\"\nat the desk"
    let text = fix.report(city: "barcelona", pack: "20261211.5", app: "1.0.1 (15)", system: "27.2", device: "iPhone16,2", language: "uk",
                          sent: Date(timeIntervalSince1970: 1_796_971_070))
    let d = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    #expect(d["pista_sol_fix"] as? Int == 1 && d["city"] as? String == "barcelona" && d["pack"] as? String == "20261211.5")
    #expect(d["app"] as? String == "1.0.1 (15)" && d["ios"] as? String == "27.2" && d["language"] as? String == "uk")
    #expect(d["court"] as? String == "way/8" && d["court_number"] as? String == "8" && d["club"] as? String == "way/1")
    #expect(d["club_name"] as? String == "Club Padel Artós" && d["bearing_deg"] as? Double == 139)
    #expect(d["comment"] as? String == "Ask \"Pau\"\nat the desk")
    let court = try #require(d["court_changes"] as? [String: [String: Any]]), club = try #require(d["club_changes"] as? [String: [String: Any]])
    #expect(court["number"]?["from"] as? String == "8" && court["number"]?["to"] as? String == "5")
    #expect(club["showers"]?["from"] is NSNull && club["showers"]?["to"] as? Bool == true)
    // all the app knew, so a fix can be judged and put in without the phone
    #expect(d["sent"] as? String == "2026-12-11T06:37:50Z" && d["device"] as? String == "iPhone16,2")
    let courtNow = try #require(d["court_now"] as? [String: Any]), clubNow = try #require(d["club_now"] as? [String: Any])
    #expect(Set(courtNow.keys) == ["number_estimated", "covered", "indoor", "lit", "access"])
    #expect(courtNow["covered"] as? Bool == false && courtNow["access"] is NSNull)
    #expect(clubNow["phone"] as? String == "+34 932 00 00 00" && clubNow["opening_hours"] as? String == "Mo-Su 08:00-22:00")
    #expect(clubNow["courts_total"] as? Int == 11 && clubNow["cafe_on_site"] as? Bool == true && clubNow["showers"] is NSNull)
    // a place is not spelled out to the width of an atom
    #expect(!text.contains("99999") && !text.contains("00000"))
}

@Test func whyAFixWasNotSent() {
    func trouble(_ code: CKError.Code) -> FixTrouble? { FixTrouble(CKError(code)) }
    #expect(trouble(.notAuthenticated) == .signedOut && trouble(.accountTemporarilyUnavailable) == .signedOut)
    #expect(trouble(.networkUnavailable) == .offline && trouble(.networkFailure) == .offline)
    #expect(trouble(.serviceUnavailable) == .other && trouble(.permissionFailure) == .other)
    #expect(FixTrouble(URLError(.notConnectedToInternet)) == .other)
    // a second try of one that did arrive
    #expect(trouble(.serverRecordChanged) == nil)
}

@Test func whoCannotSendIsToldBeforehand() {
    #expect(FixTrouble(CKAccountStatus.noAccount) == .signedOut)
    #expect(FixTrouble(CKAccountStatus.restricted) == .signedOut)
    #expect(FixTrouble(CKAccountStatus.temporarilyUnavailable) == .signedOut)
    // not sure: let them try
    #expect(FixTrouble(CKAccountStatus.couldNotDetermine) == nil)
    #expect(FixTrouble(CKAccountStatus.available) == nil)
}
