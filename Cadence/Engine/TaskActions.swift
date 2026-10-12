import SwiftData
import SwiftUI

/// Complete / delete for a task, shared by every screen that lists tasks so they all behave the
/// same — including stopping a running focus session whose task just went away.
struct TaskActions {
    let context: ModelContext
    let undo: UndoCenter
    let session: FocusSessionController
    let calendarService: CalendarService
    let preferences: Preferences

    func toggle(_ task: TaskItem) {
        let wasCompleted = task.status == .completed
        // Snapshot enough to put the task back exactly as it was, including the measured time.
        let previousStatus = task.status
        let previousCompletedAt = task.completedAt
        let previousActual = task.actualMinutes

        withAnimation(.snappy(duration: 0.28)) {
            if wasCompleted {
                task.status = .scheduled
                task.completedAt = nil
            } else {
                // Before completing the task, so its own actualMinutes calculation sees the
                // just-banked focus time rather than whatever the in-progress record still had.
                session.discardIfTracking(task, context: context)
                task.complete()
                NotificationService.cancelTaskReminder(for: task)
            }
        }
        try? context.save()
        WidgetBridge.refresh(context: context)

        guard !wasCompleted else { return }
        undo.offer("Completed") {
            withAnimation(.snappy(duration: 0.28)) {
                task.status = previousStatus
                task.completedAt = previousCompletedAt
                task.actualMinutes = previousActual
            }
            try? context.save()
            WidgetBridge.refresh(context: context)
            if preferences.notificationsEnabled {
                NotificationService.scheduleTaskReminder(for: task)
            }
        }
    }

    /// Marks the task cancelled instead of removing it from the store, so the undo toast below
    /// can restore it. Cancelled status is already filtered out of every list on this screen,
    /// so it disappears just the same.
    func delete(_ task: TaskItem) {
        let previousStatus = task.status
        // If this exact task has a focus session running, banking-and-clearing it here is what
        // actually dismisses its Live Activity/Dynamic Island — the session has no way to
        // notice its task got deleted out from under it otherwise.
        session.discardIfTracking(task, context: context)
        withAnimation(.snappy(duration: 0.26)) {
            task.status = .cancelled
        }
        try? context.save()
        WidgetBridge.refresh(context: context)
        NotificationService.cancelTaskReminder(for: task)
        if task.calendarEventID != nil {
            calendarService.removeEvent(for: task)
            task.calendarEventID = nil
        }

        undo.offer("Deleted") {
            withAnimation(.snappy(duration: 0.26)) {
                task.status = previousStatus
            }
            try? context.save()
            WidgetBridge.refresh(context: context)
            if preferences.notificationsEnabled {
                NotificationService.scheduleTaskReminder(for: task)
            }
            if preferences.calendarSyncEnabled, task.scheduledStart != nil {
                task.calendarEventID = calendarService.syncEvent(for: task)
            }
        }
    }
}
