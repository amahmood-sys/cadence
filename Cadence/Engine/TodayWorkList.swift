import Foundation

/// The single definition of "today's work" — carried-over leftovers, what's booked for today,
/// and anything with no time on it at all. `TodayView` and `WidgetBridge` used to compute this
/// independently and drifted: the widget's count silently excluded an untimed task completed
/// today because its filter checked `status.isOpen`, while the app's did not. Both now read
/// this so their counts can't disagree again. (`TimeGutterView` briefly reimplemented its own
/// version of this same split — same drift, different shape — until it was pointed back here.)
struct TodayWorkList {
    /// Booked for an earlier day and still not done — plus one completed today, so finishing an
    /// overdue task doesn't make it vanish before the day it was finished on is over. A day
    /// turning over is not a decision about the work, so it lands on today instead of staying
    /// pinned to a date that has been and gone. Oldest first — it's the part of the day already
    /// owed.
    let carriedOver: [TaskItem]
    /// Scheduled for today, in any status.
    let scheduledToday: [TaskItem]
    /// No time on it at all. Never having booked a slot is not a reason to be invisible, so
    /// these count as today's too — including ones completed today, which linger instead of
    /// vanishing the moment they're ticked, matching how the scheduled ones already behave.
    let untimedToday: [TaskItem]

    var all: [TaskItem] { carriedOver + scheduledToday + untimedToday }

    init(tasks: [TaskItem], now: Date = Date(), calendar: Calendar = .current) {
        let startOfToday = calendar.startOfDay(for: now)

        // Shared by carriedOver and untimedToday: still open, or completed today. A task
        // completed on some earlier day has already had its day of lingering and drops out.
        func isShowable(_ task: TaskItem) -> Bool {
            guard task.status != .cancelled else { return false }
            if task.status.isOpen { return true }
            return calendar.isDateInToday(task.completedAt ?? .distantPast)
        }

        carriedOver = tasks
            .filter { task in
                guard let start = task.scheduledStart, isShowable(task) else { return false }
                return start < startOfToday
            }
            .sorted { ($0.scheduledStart ?? .distantPast) < ($1.scheduledStart ?? .distantPast) }

        scheduledToday = tasks
            .filter { $0.isScheduledToday && $0.status != .cancelled }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }

        untimedToday = tasks.filter { task in
            task.scheduledStart == nil && isShowable(task)
        }
    }
}
