import Foundation
import UserNotifications

enum NotificationService {
    private static let center = UNUserNotificationCenter.current()

    @discardableResult
    static func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Current permission without prompting.
    static func isAuthorized() async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    static func scheduleTaskReminder(for task: TaskItem) {
        guard let start = task.scheduledStart, start > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = task.title
        content.body = task.estimate.map { "Starts at \(Format.clock(start)) · \(Format.duration(minutes: $0))" } ?? "Starts at \(Format.clock(start))"
        content.sound = .default

        // Five minutes of lead time is enough to close what you were doing without
        // being early enough to ignore.
        let fireDate = start.addingTimeInterval(-5 * 60)
        guard fireDate > Date() else { return }

        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let request = UNNotificationRequest(
            identifier: taskIdentifier(task),
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        )
        center.add(request)
    }

    static func cancelTaskReminder(for task: TaskItem) {
        center.removePendingNotificationRequests(withIdentifiers: [taskIdentifier(task)])
    }

    static func scheduleReflectionPrompt(minutesFromMidnight: Int) {
        scheduleReflectionPrompt(hour: minutesFromMidnight / 60, minute: minutesFromMidnight % 60)
    }

    static func scheduleReflectionPrompt(hour: Int, minute: Int) {
        let content = UNMutableNotificationContent()
        content.title = "How did today go?"
        content.body = "Take a few minutes to reflect."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "cadence.reflection",
            content: content,
            trigger: UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: hour, minute: minute),
                repeats: true
            )
        )
        center.add(request)
    }

    static func cancelReflectionPrompt() {
        center.removePendingNotificationRequests(withIdentifiers: ["cadence.reflection"])
    }

    // MARK: - Random quote notifications

    /// iOS has no "repeat daily at an unpredictable time" trigger, so this schedules one
    /// one-shot notification per day for a rolling window ahead. Re-running it replaces the
    /// same identifiers rather than adding to them, so calling it again to top up the window
    /// is always safe.
    static func scheduleRandomQuoteNotifications(
        windowStartMinutes: Int,
        windowEndMinutes: Int,
        daysAhead: Int = 14,
        calendar: Calendar = .current,
        now: Date = Date()
    ) {
        guard windowEndMinutes > windowStartMinutes else { return }

        for offset in 0..<daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let startOfDay = calendar.startOfDay(for: day)

            // Deterministic per day rather than reseeded on every call, so topping up the
            // window doesn't silently reshuffle a day that already has one pending.
            var generator = SeededGenerator(seed: randomQuoteSeed(for: startOfDay))
            let minute = Int.random(in: windowStartMinutes..<windowEndMinutes, using: &generator)
            guard let fireDate = calendar.date(byAdding: .minute, value: minute, to: startOfDay),
                  fireDate > now
            else { continue }

            let quote = QuoteLibrary.daily(for: fireDate, calendar: calendar)
            let content = UNMutableNotificationContent()
            content.title = "A thought for right now"
            content.body = "\(quote.text) — \(quote.author)"
            content.sound = .default

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            center.add(UNNotificationRequest(
                identifier: "\(randomQuotePrefix)\(offset)",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            ))
        }
    }

    static func cancelRandomQuoteNotifications(daysAhead: Int = 14) {
        center.removePendingNotificationRequests(
            withIdentifiers: (0..<daysAhead).map { "\(randomQuotePrefix)\($0)" }
        )
    }

    private static func randomQuoteSeed(for day: Date) -> UInt64 {
        UInt64(bitPattern: Int64(day.timeIntervalSinceReferenceDate))
    }

    private static let randomQuotePrefix = "cadence.randomquote."

    // MARK: - Daily motivation

    static func scheduleDailyMotivation(minutesFromMidnight: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Today's line"
        content.body = "Open Cadence for today's quote."
        content.sound = .default

        center.add(UNNotificationRequest(
            identifier: "cadence.dailymotivation",
            content: content,
            trigger: UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: minutesFromMidnight / 60, minute: minutesFromMidnight % 60),
                repeats: true
            )
        ))
    }

    static func cancelDailyMotivation() {
        center.removePendingNotificationRequests(withIdentifiers: ["cadence.dailymotivation"])
    }

    // MARK: - Custom reminder rules

    /// `.daily` and `.weekdays` use native repeating triggers — one slot each, forever.
    /// `.random` needs the same one-shot-per-day approach as the built-in quote notifications,
    /// since there is no repeating trigger for "some time in this window, every day."
    static func scheduleReminderRule(_ rule: ReminderRule, calendar: Calendar = .current, now: Date = Date()) {
        cancelReminderRule(rule)
        guard rule.isEnabled else { return }

        switch rule.repeatPattern {
        // A repeating trigger freezes its content, so a quote would be the same one every day.
        // Quotes get a rolling batch of one-shots instead, topped up on each foreground.
        case .daily where rule.contentKind == .quote, .weekdays where rule.contentKind == .quote:
            for offset in 0..<reminderDaysAhead {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                      rule.repeatPattern == .daily || !calendar.isDateInWeekend(day),
                      let fireDate = calendar.date(bySettingHour: rule.hour, minute: rule.minute, second: 0, of: day),
                      fireDate > now
                else { continue }
                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
                center.add(UNNotificationRequest(
                    identifier: reminderIdentifier(rule, suffix: "random.\(offset)"),
                    content: reminderContent(rule, on: fireDate, calendar: calendar),
                    trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                ))
            }

        case .daily:
            center.add(UNNotificationRequest(
                identifier: reminderIdentifier(rule, suffix: "daily"),
                content: reminderContent(rule, on: now, calendar: calendar),
                trigger: UNCalendarNotificationTrigger(
                    dateMatching: DateComponents(hour: rule.hour, minute: rule.minute),
                    repeats: true
                )
            ))

        case .weekdays:
            // DateComponents carries one weekday per trigger, so Monday–Friday takes five.
            for weekday in 2...6 {
                center.add(UNNotificationRequest(
                    identifier: reminderIdentifier(rule, suffix: "weekday.\(weekday)"),
                    content: reminderContent(rule, on: now, calendar: calendar),
                    trigger: UNCalendarNotificationTrigger(
                        dateMatching: DateComponents(hour: rule.hour, minute: rule.minute, weekday: weekday),
                        repeats: true
                    )
                ))
            }

        case .random:
            guard rule.windowEndMinutes > rule.windowStartMinutes else { return }
            for offset in 0..<reminderDaysAhead {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                let startOfDay = calendar.startOfDay(for: day)
                // From the UUID's bytes: `hashValue` is reseeded every launch, which moved
                // today's time on each relaunch and could fire it twice.
                let ruleSeed = withUnsafeBytes(of: rule.id.uuid) { $0.loadUnaligned(as: UInt64.self) }
                var generator = SeededGenerator(seed: randomQuoteSeed(for: startOfDay) &+ ruleSeed)
                let minute = Int.random(in: rule.windowStartMinutes..<rule.windowEndMinutes, using: &generator)
                guard let fireDate = calendar.date(byAdding: .minute, value: minute, to: startOfDay),
                      fireDate > now
                else { continue }

                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
                center.add(UNNotificationRequest(
                    identifier: reminderIdentifier(rule, suffix: "random.\(offset)"),
                    content: reminderContent(rule, on: fireDate, calendar: calendar),
                    trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                ))
            }
        }
    }

    static func cancelReminderRule(_ rule: ReminderRule) {
        var identifiers = [reminderIdentifier(rule, suffix: "daily")]
        identifiers += (2...6).map { reminderIdentifier(rule, suffix: "weekday.\($0)") }
        identifiers += (0..<reminderDaysAhead).map { reminderIdentifier(rule, suffix: "random.\($0)") }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private static let reminderDaysAhead = 14

    private static func reminderIdentifier(_ rule: ReminderRule, suffix: String) -> String {
        "cadence.reminder.\(rule.id.uuidString).\(suffix)"
    }

    private static func reminderContent(_ rule: ReminderRule, on date: Date, calendar: Calendar) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = rule.title.isEmpty ? "Cadence" : rule.title
        switch rule.contentKind {
        case .quote:
            let quote = QuoteLibrary.daily(for: date, calendar: calendar)
            content.body = "\(quote.text) — \(quote.author)"
        case .custom:
            content.body = rule.message.isEmpty ? "Cadence" : rule.message
        }
        content.sound = .default
        return content
    }

    /// Focus boundaries are scheduled ahead of time; they are never posted reactively when
    /// the app notices a phase ending. A suspended app never notices, so a reactive post
    /// means no alert at all whenever the timer is doing its actual job.
    static func scheduleFocusAlert(index: Int, at date: Date, title: String, body: String) {
        let interval = date.timeIntervalSinceNow
        guard interval > 0 else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        center.add(UNNotificationRequest(
            identifier: "\(focusAlertPrefix)\(index)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        ))
    }

    /// Cancels by identifier instead of filtering the pending list, so a cancel
    /// immediately followed by a reschedule cannot delete the alerts it just replaced.
    static func cancelFocusAlerts(count: Int) {
        guard count > 0 else { return }
        center.removePendingNotificationRequests(
            withIdentifiers: (0..<count).map { "\(focusAlertPrefix)\($0)" }
        )
    }

    /// Without a delegate iOS suppresses local notifications while the app is frontmost, so
    /// a phase would change silently for anyone watching the timer.
    static func startForegroundAlerts() {
        center.delegate = presenter
    }

    private static let focusAlertPrefix = "cadence.focus."
    private static let presenter = ForegroundAlertPresenter()

    private static func taskIdentifier(_ task: TaskItem) -> String {
        "cadence.task.\(task.id.uuidString)"
    }
}

private final class ForegroundAlertPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// Splitmix64 — enough to pick a stable minute-of-day per calendar day without pulling in a
/// dependency. Same seed always produces the same minute, so re-scheduling to top up the
/// rolling window never reshuffles a day that already has a notification pending.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
