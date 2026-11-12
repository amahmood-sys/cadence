#if DEBUG
import Foundation
import SwiftData
import EventKit
import ActivityKit

/// Fills a Debug build with a believable student day for App Store screenshots. Only runs when
/// launched with `-seedScreenshots`, and only exists in Debug, so it can never touch real data.
enum ScreenshotSeed {
    static func runIfRequested(_ context: ModelContext) {
        let args = ProcessInfo.processInfo.arguments
        let reel = args.contains("-seedReel")
        guard reel || args.contains("-seedScreenshots") else { return }
        try? context.delete(model: TaskItem.self)
        // A take killed mid-focus leaves its Live Activity behind; the next take would stack a second one.
        for activity in Activity<FocusActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let base = calendar.date(byAdding: .day, value: day, to: today)!
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
        }
        func add(_ title: String, _ category: TaskCategory, day: Int, _ hour: Int, _ minute: Int = 0, minutes: Int, done: Int? = nil) {
            let task = TaskItem(title: title, estimatedMinutes: minutes, category: category)
            let start = at(day, hour, minute)
            task.schedule(start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)))
            if let done {
                task.status = .completed
                task.completedAt = start.addingTimeInterval(TimeInterval(done * 60))
                task.actualMinutes = done
            }
            context.insert(task)
        }

        if reel {
            // The reel's week is mostly calendar (see `seedReelCalendar`); only two tasks exist yet.
            add("Econ problem set 4", .study, day: 1, 16, minutes: 60)
            add("History reading, ch. 9", .study, day: 3, 13, minutes: 45)
            try? context.save()
            return
        }

        add("Calc problem set 6", .study, day: 0, 8, 30, minutes: 60, done: 55)
        add("Econ lecture notes", .study, day: 0, 10, minutes: 45, done: 40)
        add("History essay outline", .study, day: 0, 11, 30, minutes: 45, done: 50)
        add("Econ reading, ch. 7", .study, day: 0, 14, minutes: 60)
        add("Calc study group", .study, day: 0, 16, minutes: 90)
        add("Gym", .fitness, day: 0, 18, minutes: 60)
        add("Email TA about Econ midterm", .admin, day: 0, 19, 30, minutes: 15)
        add("Calc quiz review", .study, day: 1, 10, minutes: 60)
        add("Econ problem set", .study, day: 2, 10, minutes: 90)
        add("History reading", .study, day: 3, 14, minutes: 60)
        add("Gym", .fitness, day: 4, 9, minutes: 60)
        context.insert(TaskItem(title: "Buy printer ink", estimatedMinutes: 15, category: .errand))
        try? context.save()
    }

    /// Lectures and a café shift for the promo reel, so the scheduler has a real week to work
    /// around. Lives in its own "Classes" calendar, rebuilt each launch so reseeding never doubles up.
    static func seedReelCalendar() async {
        guard ProcessInfo.processInfo.arguments.contains("-seedReel") else { return }
        let store = EKEventStore()
        guard (try? await store.requestFullAccessToEvents()) == true,
              let source = store.defaultCalendarForNewEvents?.source
                ?? store.sources.first(where: { $0.sourceType == .local })
        else { return }
        for old in store.calendars(for: .event) where old.title == "Classes" {
            try? store.removeCalendar(old, commit: true)
        }
        let classes = EKCalendar(for: .event, eventStore: store)
        classes.title = "Classes"
        classes.source = source
        guard (try? store.saveCalendar(classes, commit: true)) != nil else { return }

        let calendar = Calendar.current
        guard let weekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else { return }
        // weekday: Foundation numbering, 1 = Sunday.
        func event(_ title: String, _ weekdays: [Int], _ hour: Int, _ minute: Int, minutes: Int) {
            for weekday in weekdays {
                guard let day = calendar.date(byAdding: .day, value: weekday - calendar.firstWeekday, to: weekStart),
                      let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { continue }
                let e = EKEvent(eventStore: store)
                e.title = title
                e.calendar = classes
                e.startDate = start
                e.endDate = start.addingTimeInterval(TimeInterval(minutes * 60))
                try? store.save(e, span: .thisEvent, commit: false)
            }
        }
        event("Econ 101 lecture", [2, 4, 6], 10, 0, minutes: 50)
        event("Calc II lecture", [3, 5], 9, 0, minutes: 75)
        event("History seminar", [3, 5], 11, 0, minutes: 75)
        event("Calc recitation", [4], 14, 0, minutes: 50)
        event("Shift at the campus café", [5], 13, 0, minutes: 240)
        event("Shift at the campus café", [7], 10, 0, minutes: 240)
        try? store.commit()
    }
}
#endif
