import Foundation
import Testing
@testable import PistaSolKit

private func range(_ from: Int, _ to: Int) -> OpeningWeek.Range { .init(from: from * 60, to: to * 60) }

@Test func aWeekIsReadAsGroupsOfDaysWithTheSameHours() throws {
    let week = try #require(OpeningWeek("Mo-Fr 07:00-24:00; Sa,Su,PH 08:30-14:30,16:30-21:30"))
    #expect(week.groups.map(\.days) == [[0, 1, 2, 3, 4], [5, 6, 7]])     // 7: public holidays
    #expect(week.groups[0].ranges == [range(7, 0)])                      // midnight is the day's end
    #expect(week.groups[1].ranges == [.init(from: 510, to: 870), .init(from: 990, to: 1290)])
    #expect(week.closedDays == [])
}

@Test func laterHoursWinAndDaysLeftOutAreClosed() throws {
    let week = try #require(OpeningWeek("Mo-Sa 08:00-22:00; Sa 09:00-14:00"))
    #expect(week.groups.map(\.days) == [[0, 1, 2, 3, 4], [5]])
    #expect(week.closedDays == [6])
    #expect(try #require(OpeningWeek("Mo-Su 08:00-22:00; Su off")).closedDays == [6])
    #expect(try #require(OpeningWeek("08:00-22:00")).groups.map(\.days) == [[0, 1, 2, 3, 4, 5, 6]])
    #expect(try #require(OpeningWeek("24/7")).groups[0].ranges == [range(0, 0)])
    #expect(try #require(OpeningWeek("")).groups.isEmpty)                // nothing known yet
    #expect(OpeningWeek("from 8 till late") == nil)
}

@Test func aWeekIsWrittenAsItIsMapped() throws {
    for text in ["Mo-Fr 07:00-24:00; Sa,Su,PH 08:30-23:00", "Mo-Fr 06:45-22:45; Sa 08:30-13:45; Su 09:00-13:30",
                 "Mo-Su 07:00-01:00", "Mo-Su,PH 08:00-22:30", "Mo 16:00-21:30; Tu-Su 09:00-21:30",
                 "Mo-Fr 08:00-23:30; Sa,Su,PH 08:30-14:30,16:30-21:30", "Mo-Su 08:00-23:00; Dec 25 off",
                 "Mo-Fr 08:00-22:30; Sa,Su,PH 08:00-22:00; Jan 01,Dec 25 off", "Mo-Fr 08:00-20:00; Sa,Su off",
                 "Mo-Su 09:00-22:00; PH off"] {
        #expect(try #require(OpeningWeek(text)).text == text)
    }
    #expect(try #require(OpeningWeek("Mo-Fr 08:00-20:00")).text == "Mo-Fr 08:00-20:00; Sa,Su off")
    #expect(try #require(OpeningWeek("")).text == "")
}

@Test func twoWeeksWithTheSameHoursAreTheSame() throws {
    let a = try #require(OpeningWeek("Mo-Fr 08:00-22:00; Sa-Su 09:00-21:00")), b = try #require(OpeningWeek("Mo-Fr 08:00-22:00; Sa,Su 09:00-21:00"))
    #expect(a.hasSameHours(as: b))
    #expect(!a.hasSameHours(as: try #require(OpeningWeek("Mo-Fr 08:00-22:00; Sa,Su 09:00-20:00"))))
}

@Test func aDayHasOneGroup() throws {
    var week = try #require(OpeningWeek("Mo-Fr 08:00-22:00; Sa,Su 09:00-21:00"))
    let weekend = week.groups[1].id
    week.toggle(4, in: weekend)                         // Friday goes over to the weekend's hours
    #expect(week.groups.map(\.days) == [[0, 1, 2, 3], [4, 5, 6]])
    week.toggle(6, in: weekend)                         // and Sunday to no hours at all
    #expect(week.groups[1].days == [4, 5] && week.closedDays == [6])
    #expect(week.text == "Mo-Th 08:00-22:00; Fr,Sa 09:00-21:00; Su off")
}

@Test func hoursCanBeAddedAndTakenAway() throws {
    var week = try #require(OpeningWeek("Mo-Fr 08:00-22:00"))
    week.addGroup()
    #expect(week.groups[1].days == [5, 6])              // the days that had none
    #expect(Set(week.groups.map(\.id)).count == 2)
    week.addBreak(in: week.groups[0].id)
    #expect(week.groups[0].ranges.count == 2 && week.groups[0].ranges[0].from == 480 && week.groups[0].ranges[1].to == 1320)
    week.removeBreak(in: week.groups[0].id)
    #expect(week.groups[0].ranges == [range(8, 22)])
    week.removeGroup(week.groups[1].id)
    #expect(week.groups.count == 1)
    var empty = try #require(OpeningWeek(""))
    empty.addGroup()
    #expect(empty.groups[0].days == [0, 1, 2, 3, 4, 5, 6])
    #expect(empty.text == "Mo-Su 09:00-22:00")
}

@Test func aWebsiteIsShownWithoutItsScheme() {
    let site = "https://www.dir.cat/en/gyms-barcelona/campus/"
    var club = Club(id: "way/1", name: nil, center: origin, address: nil, phone: nil, website: site,
                    openingHours: nil, playtomicURL: nil, note: nil, verified: false, aliases: [], courtsTotal: nil)
    var fix = CourtFix(court: openCourt(bearing: 0), club: club, onSite: [])
    #expect(fix.website == "www.dir.cat/en/gyms-barcelona/campus")
    #expect(fix.changes.isEmpty)
    fix.website = "dir.cat"
    #expect(fix.changes == [.init(about: .club, field: "website", from: .text(site), to: .text("https://dir.cat"))])
    fix.website = "http://dir.cat/"
    #expect(fix.changes.first?.to == .text("http://dir.cat/"))
    club.website = nil
    #expect(CourtFix(court: openCourt(bearing: 0), club: club, onSite: []).changes.isEmpty)
}

@Test func aBreakLiesInsideTheHours() throws {
    func broken(_ hours: String) throws -> String {
        var week = try #require(OpeningWeek("Mo-Su " + hours))
        week.addBreak(in: week.groups[0].id)
        return week.text
    }
    #expect(try broken("09:00-22:00") == "Mo-Su 09:00-14:00,16:00-22:00")
    #expect(try broken("17:00-23:00") == "Mo-Su 17:00-19:30,20:30-23:00")
    #expect(try broken("09:30-14:00") == "Mo-Su 09:30-11:00,12:00-14:00")
    #expect(try broken("18:00-02:00") == "Mo-Su 18:00-21:30,22:30-02:00")
}
