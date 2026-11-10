#if DEBUG
import Foundation
import SwiftData

/// Fills a Debug build with a believable student day for App Store screenshots. Only runs when
/// launched with `-seedScreenshots`, and only exists in Debug, so it can never touch real data.
enum ScreenshotSeed {
    static func runIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedScreenshots") else { return }
        try? context.delete(model: TaskItem.self)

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
}
#endif
