import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(UndoCenter.self) private var undo
    @Environment(FocusSessionController.self) private var session
    @Query private var preferenceRecords: [Preferences]

    @State private var focusTask: TaskItem?
    @State private var detailTask: TaskItem?

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TimeDialView(now: Date(), calendar: .current)
                    .padding(Theme.gutter)

                Divider()
                    .padding(.vertical, 12)

                TimeGutterView(
                    now: Date(),
                    calendar: .current,
                    calendarService: calendarService,
                    onToggleComplete: { toggle($0) },
                    onOpenDetail: { detailTask = $0 },
                    onDelete: { delete($0) }
                )
            }
            .background(Theme.canvas)
            .dismissKeyboardOnTap()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(greeting)
            .toolbar { ToolbarItem(placement: .primaryAction) { SettingsButton() } }
        }
        .fullScreenCover(item: $focusTask) { task in
            FocusSessionView(task: task)
        }
        .sheet(item: $detailTask) { task in
            TaskDetailView(task: task) { focusTask = task }
        }
    }

    // MARK: - Actions

    private func toggle(_ task: TaskItem) {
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
    private func delete(_ task: TaskItem) {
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

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 0..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }
}
