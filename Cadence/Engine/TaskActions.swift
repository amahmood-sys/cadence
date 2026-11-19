import StoreKit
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
        var spawned: TaskItem?

        withAnimation(.snappy(duration: 0.28)) {
            if wasCompleted {
                // An untimed task goes back to the inbox, not to "Scheduled" with no time.
                task.status = task.scheduledStart == nil ? .inbox : .scheduled
                task.completedAt = nil
                if preferences.notificationsEnabled { NotificationService.scheduleTaskReminder(for: task) }
            } else {
                // Before completing the task, so its own actualMinutes calculation sees the
                // just-banked focus time rather than whatever the in-progress record still had.
                session.discardIfTracking(task, context: context)
                task.complete()
                NotificationService.cancelTaskReminder(for: task)
                spawned = continueSeries(after: task)
            }
        }
        try? context.save()
        WidgetBridge.refresh(context: context)

        guard !wasCompleted else { return }
        askForReviewIfEarned()
        undo.offer("Completed") {
            withAnimation(.snappy(duration: 0.28)) {
                task.status = previousStatus
                task.completedAt = previousCompletedAt
                task.actualMinutes = previousActual
                if let spawned {
                    task.repeatRaw = spawned.repeatRaw
                    NotificationService.cancelTaskReminder(for: spawned)
                    calendarService.removeEvent(for: spawned)
                    context.delete(spawned)
                }
            }
            try? context.save()
            WidgetBridge.refresh(context: context)
            if preferences.notificationsEnabled {
                NotificationService.scheduleTaskReminder(for: task)
            }
        }
    }

    /// Second review moment, for people who never run a long focus session: a fifth finished task
    /// means the app has been useful. Shares the once-per-version cap (same key) with the focus prompt.
    private func askForReviewIfEarned() {
        let key = "lastReviewPromptVersion"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let completed = TaskStatus.completed.rawValue
        let done = (try? context.fetchCount(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.statusRaw == completed }))) ?? 0
        guard done >= 5, UserDefaults.standard.string(forKey: key) != version else { return }
        UserDefaults.standard.set(version, forKey: key)
        Task { @MainActor in
            // Let the tick animation and undo toast land first, like the focus prompt does.
            try? await Task.sleep(for: .seconds(1.5))
            guard let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
            AppStore.requestReview(in: scene)
        }
    }

    /// Completes whatever was ticked in the Today widget since the app last ran. No undo toast:
    /// the tap happened somewhere else, maybe hours ago, and the task can be unticked here.
    func applyWidgetCompletions() {
        let ids = WidgetCompletions.pending
        guard !ids.isEmpty else { return }
        let tasks = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        // An ID with no open task (deleted, or already done on another device) is just dropped.
        for task in tasks where ids.contains(task.id) && task.status.isOpen {
            session.discardIfTracking(task, context: context)
            task.complete()
            NotificationService.cancelTaskReminder(for: task)
            continueSeries(after: task)
        }
        try? context.save()
        WidgetCompletions.clear(ids)
        WidgetBridge.refresh(context: context)
    }

    /// Creates the next task in a repeating series and moves the rule onto it, so un-ticking
    /// and re-ticking the finished one can't create a second copy. Caller saves.
    @discardableResult
    func continueSeries(after task: TaskItem) -> TaskItem? {
        guard let next = task.nextOccurrence() else { return nil }
        context.insert(next)
        task.repeatRule = .never
        if preferences.notificationsEnabled {
            NotificationService.scheduleTaskReminder(for: next)
        }
        if preferences.calendarSyncEnabled {
            next.calendarEventID = calendarService.syncEvent(for: next)
        }
        return next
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
        // Before the save, so the cleared ID is actually stored.
        if task.calendarEventID != nil, calendarService.removeEvent(for: task) {
            task.calendarEventID = nil
        }
        try? context.save()
        WidgetBridge.refresh(context: context)
        NotificationService.cancelTaskReminder(for: task)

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
