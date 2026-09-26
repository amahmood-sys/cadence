import SwiftUI
import SwiftData

/// Everything scheduled, across every day — not just today. `TodayView` only ever shows today's
/// slice of the day, so a task booked for tomorrow (or any later day) had no home to be seen in
/// until you happened to open Focus, which ranked candidates by priority rather than by when
/// they're actually booked. This is that home: grouped by day, chronological, tap a task to open
/// it — starting a focus session happens from there, via the same "Focus" action `TodayView`'s
/// task detail already offers.
struct ScheduleView: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(UndoCenter.self) private var undo
    @Environment(FocusSessionController.self) private var session
    @Query private var tasks: [TaskItem]
    @Query private var preferenceRecords: [Preferences]
    @State private var detailTask: TaskItem?
    @State private var focusTask: TaskItem?

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    private let calendar = Calendar.current

    private var scheduled: [TaskItem] {
        tasks
            .filter { $0.status.isOpen && $0.scheduledStart != nil }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
    }

    /// Open tasks with no time at all — previously invisible on this screen entirely, since
    /// everything here was grouped by `scheduledStart`. Gets its own trailing section instead
    /// of being dropped.
    private var unscheduled: [TaskItem] {
        tasks
            .filter { $0.status.isOpen && $0.scheduledStart == nil }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private var groups: [(day: Date, tasks: [TaskItem])] {
        let grouped = Dictionary(grouping: scheduled) { calendar.startOfDay(for: $0.scheduledStart ?? .distantFuture) }
        return grouped.keys.sorted().map { day in (day, grouped[day] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if scheduled.isEmpty && unscheduled.isEmpty {
                        emptyState
                    } else {
                        ForEach(groups, id: \.day) { group in
                            daySection(group.day, group.tasks)
                        }
                        if !unscheduled.isEmpty {
                            noTimeSection
                        }
                    }
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .navigationTitle("Schedule")
        }
        .sheet(item: $detailTask) { task in
            TaskDetailView(task: task) { focusTask = task }
        }
        .fullScreenCover(item: $focusTask) { task in
            FocusSessionView(task: task)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nothing on deck")
                .font(.headline)
            Text("Capture something from Day and it shows up here — timed or not, today or later.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var noTimeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "No time")
            VStack(spacing: 0) {
                ForEach(unscheduled) { task in
                    Button {
                        detailTask = task
                    } label: {
                        noTimeRow(task)
                    }
                    .buttonStyle(.plain)
                    // Not a List, so .swipeActions has no effect — a context menu is the
                    // reliable equivalent in a plain ScrollView.
                    .contextMenu {
                        Button(role: .destructive) { delete(task) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }

                    if task.id != unscheduled.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    private func daySection(_ day: Date, _ tasks: [TaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: Format.relativeDay(day))
            VStack(spacing: 0) {
                ForEach(tasks) { task in
                    Button {
                        detailTask = task
                    } label: {
                        row(task)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) { delete(task) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }

                    if task.id != tasks.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    private func row(_ task: TaskItem) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                // Not force-unwrapped: removing a task's time from its detail sheet re-renders
                // this row with the time already nil, a beat before the list drops it — the
                // `!` that used to be here crashed the app on "Remove the time".
                if let start = task.scheduledStart {
                    Text(Format.clock(start))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text(task.title)
                    .font(.subheadline)
                    .fontWeight(.medium)
            }
            Spacer()
            Image(systemName: task.category.symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        // Without this, the Spacer's empty space doesn't count as part of the button — only
        // the text and icon did, so most of the row's width silently ignored taps.
        .contentShape(Rectangle())
    }

    /// Marks the task cancelled instead of removing it from the store, so the undo toast below
    /// can restore it. Cancelled status is already filtered out of `scheduled`/`unscheduled`,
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

    private func noTimeRow(_ task: TaskItem) -> some View {
        HStack(spacing: 12) {
            Text(task.title)
                .font(.subheadline)
                .fontWeight(.medium)
            Spacer()
            Image(systemName: task.category.symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
