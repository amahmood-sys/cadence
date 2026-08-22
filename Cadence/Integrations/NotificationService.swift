import Foundation
import UserNotifications

enum NotificationService {
    private static let center = UNUserNotificationCenter.current()

    @discardableResult
    static func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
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
