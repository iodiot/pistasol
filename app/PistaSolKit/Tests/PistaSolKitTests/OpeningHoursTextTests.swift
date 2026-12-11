import Foundation
import Testing
@testable import PistaSolKit

let englishHours = OpeningHoursWords(days: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
                                     months: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"],
                                     holidays: "holidays", closed: "closed", allDay: "open 24 hours")

/// The rows as single lines, for checking the wording.
func readableOpeningHours(_ text: String, words: OpeningHoursWords) -> [String]? {
    openingHoursRows(text, words: words, on: AppLike.local("2026-12-10T12:00"), timeZone: madrid)?
        .map { [$0.days, $0.times].compactMap { $0 }.joined(separator: " ") }
}

@Test func hoursReadOneLinePerRule() {
    #expect(readableOpeningHours("Mo-Fr 08:00-23:30; Sa,Su,PH 08:30-14:30,16:30-21:30", words: englishHours)
            == ["Mon–Fri 08:00–23:30", "Sat, Sun, holidays 08:30–14:30, 16:30–21:30"])
}

@Test func closedDaysAndDatesAreSpelledOut() {
    #expect(readableOpeningHours("Mo-Fr 08:00-22:30; Sa,Su,PH 08:00-22:00; Jan 01,Dec 25 off", words: englishHours)
            == ["Mon–Fri 08:00–22:30", "Sat, Sun, holidays 08:00–22:00", "1 Jan, 25 Dec closed"])
}

@Test func everyDayHoursAndAllDay() {
    #expect(readableOpeningHours("08:00-22:00", words: englishHours) == ["08:00–22:00"])
    #expect(readableOpeningHours("24/7", words: englishHours) == ["open 24 hours"])
    #expect(readableOpeningHours("Mo-Su 07:00-01:00", words: englishHours) == ["Mon–Sun 07:00–01:00"])
}

@Test func whatCannotBeReadIsLeftAlone() {
    #expect(readableOpeningHours("by appointment", words: englishHours) == nil)
    #expect(readableOpeningHours("Jun-Sep Su 09:00-14:00", words: englishHours) == nil)
}

// MARK: today and whether it is open

let pompeia = "Mo-Fr 08:00-22:30; Sa,Su,PH 08:00-22:00; Jan 01,Dec 25 off"

@Test func publicHolidaysDoNotMakeHoursUnreadable() {
    let sat = AppLike.local("2026-06-20T12:00")
    #expect(labels(openIntervals("Mo-Fr 08:00-23:30; Sa,Su,PH 08:30-14:30,16:30-21:30", on: sat, timeZone: madrid))
            == ["08:30-14:30", "16:30-21:30"])
}

@Test func datesOverrideTheirWeekday() {
    #expect(labels(openIntervals(pompeia, on: AppLike.local("2026-12-25T12:00"), timeZone: madrid)) == [])   // a Friday
    #expect(labels(openIntervals(pompeia, on: AppLike.local("2026-12-10T12:00"), timeZone: madrid)) == ["08:00-22:30"])
}

@Test func rowsSayWhichOneIsToday() throws {
    let rows = try #require(openingHoursRows(pompeia, words: englishHours, on: AppLike.local("2026-12-10T12:00"), timeZone: madrid))
    #expect(rows.map(\.days) == ["Mon–Fri", "Sat, Sun, holidays", "1 Jan, 25 Dec"])
    #expect(rows.map(\.times) == ["08:00–22:30", "08:00–22:00", "closed"])
    #expect(rows.map(\.isToday) == [true, false, false])
    let christmas = try #require(openingHoursRows(pompeia, words: englishHours, on: AppLike.local("2026-12-25T12:00"), timeZone: madrid))
    #expect(christmas.map(\.isToday) == [false, false, true])
}

@Test func openOrClosedAtTheShownTime() {
    func at(_ s: String) -> OpenStatus? { openStatus(pompeia, at: AppLike.local(s), timeZone: madrid) }
    #expect(at("2026-12-10T17:00") == .open(until: AppLike.local("2026-12-10T22:30")))
    #expect(at("2026-12-10T07:00") == .closed(opensAt: AppLike.local("2026-12-10T08:00")))
    #expect(at("2026-12-10T23:00") == .closed(opensAt: nil))
    #expect(at("2026-12-25T12:00") == .closedAllDay)
    #expect(openStatus("by appointment", at: AppLike.local("2026-12-10T12:00"), timeZone: madrid) == nil)
}

@Test func openPastMidnight() {
    let hours = "Mo-Fr 07:00-00:30; Sa 08:00-21:00"
    func at(_ s: String) -> OpenStatus? { openStatus(hours, at: AppLike.local(s), timeZone: madrid) }
    #expect(at("2026-12-14T23:50") == .open(until: AppLike.local("2026-12-15T00:30")))   // a Monday
    #expect(at("2026-12-15T00:10") == .open(until: AppLike.local("2026-12-15T00:30")))
    #expect(at("2026-12-15T00:40") == .closed(opensAt: AppLike.local("2026-12-15T07:00")))
    #expect(at("2026-12-19T00:10") == .open(until: AppLike.local("2026-12-19T00:30")))   // Friday's night, on Saturday
    #expect(at("2026-12-20T12:00") == .closedAllDay)                                     // Sunday
    #expect(at("2026-12-14T00:10") == .closed(opensAt: AppLike.local("2026-12-14T07:00")))   // Sunday had no night
}

@Test func theFirstOfSeveralPhones() {
    #expect(callablePhone("+34917388100;+34917388121") == "+34917388100")
    #expect(callablePhone("+34 918602199;+34 630 866834") == "+34918602199")
    #expect(callablePhone("917 388 100 / 917 388 121") == "917388100")
    #expect(callablePhone("+34 (93) 123-45-67") == "+34931234567")
    #expect(callablePhone("ask at the bar") == nil)
}
