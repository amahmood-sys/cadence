import Foundation
import Testing
@testable import Cadence

struct SchedulingEngineRehomeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// Tuesday 17 Nov 2026, 08:00 — before a 9–17 workday.
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: 8))! }

    private var engine: SchedulingEngine {
        SchedulingEngine(calendar: calendar, workdayStartMinutes: 9 * 60, workdayEndMinutes: 17 * 60,
                         minimumBreakMinutes: 0, productivity: ProductivityProfile())
    }

    private func inputs(_ minutes: Int, _ importance: Importance) -> SchedulingInputs {
        SchedulingInputs(durationMinutes: minutes, preferredDay: nil, explicitTime: nil,
                         partOfDay: nil, deadline: nil, importance: importance)
    }

    @Test func twoTasksNeverShareAnOpening() {
        let a = UUID(), b = UUID()
        let result = engine.rehome([(a, inputs(60, .normal)), (b, inputs(60, .normal))], busy: [], now: now)
        let slotA = try! #require(result[a]), slotB = try! #require(result[b])
        #expect(!(slotA.start < slotB.end && slotB.start < slotA.end))
    }

    @Test func moreImportantTaskPicksFirst() {
        // Only one hour free today; the critical task should get it.
        let busyStart = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: now)!
        let busyEnd = calendar.date(bySettingHour: 17, minute: 0, second: 0, of: now)!
        let busy = [BusyInterval(start: busyStart, end: busyEnd, title: "Meeting", isCalendarEvent: true)]
        let low = UUID(), critical = UUID()
        let result = engine.rehome([(low, inputs(60, .low)), (critical, inputs(60, .critical))], busy: busy, now: now)
        #expect(calendar.isDate(result[critical]!.start, inSameDayAs: now))
        #expect(!calendar.isDate(result[low]!.start, inSameDayAs: now))
    }
}
