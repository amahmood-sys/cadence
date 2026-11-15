import Foundation
import Testing
@testable import Cadence

/// Phrases that were misread before; each one is the bug it guards.
struct LocalTaskParserTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// Saturday 14 Nov 2026, 09:00.
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: 9))! }

    private func parse(_ text: String) -> ParsedTask { LocalTaskParser(calendar: calendar).parse(text, now: now) }

    private func hourMinute(_ date: Date?) -> String? {
        date.map { String(format: "%02d:%02d", calendar.component(.hour, from: $0), calendar.component(.minute, from: $0)) }
    }

    @Test func tonightKeepsTheEvening() {
        let task = parse("gym tonight")
        #expect(task.partOfDay == .evening)
        #expect(task.title == "Gym")
    }

    @Test func inTwoHoursIsAStartNotALength() {
        let task = parse("call mom in 2 hours")
        #expect(hourMinute(task.explicitTime) == "11:00")
        #expect(!task.durationWasExplicit)
    }

    @Test func titlesKeepTheirWords() {
        #expect(parse("address envelopes").title == "Address envelopes")
        #expect(parse("check in").title == "Check in")
        #expect(parse("hand essay in").title == "Hand essay in")
        #expect(parse("Email Professor Smith about CS101").title == "Email Professor Smith about CS101")
        #expect(parse("gym on monday").title == "Gym")
        #expect(parse("tomorrow I need to call Mom").title == "Call Mom")
    }

    @Test func everyMondayStartsOnMonday() {
        let task = parse("gym every monday")
        #expect(task.scheduledDay.map { calendar.component(.weekday, from: $0) } == 2)
    }

    @Test func timeGaps() {
        #expect(hourMinute(parse("dinner at 7").explicitTime) == "19:00")
        #expect(hourMinute(parse("meeting 15:30").explicitTime) == "15:30")
        #expect(hourMinute(parse("check in with Sam at 8 tonight").explicitTime) == "20:00")
        let byFive = parse("submit essay by 5pm")
        #expect(byFive.explicitTime == nil)
        #expect(hourMinute(byFive.deadline) == "17:00")
        #expect(parse("read tmrw").scheduledDay == calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)))
    }
}
