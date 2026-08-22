import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(UndoCenter.self) private var undo
    @Query private var tasks: [TaskItem]
    @Query private var preferenceRecords: [Preferences]
    @Query private var reflections: [Reflection]

    @State private var focusTask: TaskItem?
    @State private var detailTask: TaskItem?

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    /// The one shared definition of "today's work" — also read by WidgetBridge and PlanView,
    /// so the app, the widget and the Plan tab can't disagree about what counts.
    private var work: TodayWorkList { TodayWorkList(tasks: tasks) }

    private var todaysTasks: [TaskItem] { work.scheduledToday }
    private var carriedOver: [TaskItem] { work.carriedOver }
    private var untimedToday: [TaskItem] { PriorityEngine.ranked(work.untimedToday) }

    private var unscheduled: [TaskItem] {
        PriorityEngine.ranked(tasks.filter { $0.status == .inbox && $0.scheduledStart == nil })
    }

    private var priorities: [TaskItem] {
        Array(PriorityEngine.ranked(tasks.filter(\.status.isOpen)).prefix(3))
    }

    private var todaysEvents: [BusyInterval] { calendarService.events(on: Date()) }

    /// Everything the day is carrying, booked or not — counted over the same set the timeline
    /// lists, so the headline never disagrees with the rows under it.
    private var todaysWork: [TaskItem] { carriedOver + todaysTasks + untimedToday }

    private var plannedMinutes: Int {
        todaysWork.filter { $0.status != .completed }.reduce(0) { $0 + ($1.estimate ?? 0) }
    }

    private var completedCount: Int {
        todaysWork.filter { $0.status == .completed }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(preferences.visibleModules) { module in
                        moduleView(module)
                    }
                }
                .padding(Theme.gutter)
                .padding(.bottom, 8)
            }
            .background(Theme.canvas)
            // Simultaneous so a tap on empty space dismisses the keyboard without
            // swallowing taps meant for the rows and buttons inside.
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

    // MARK: - Modules

    @ViewBuilder
    private func moduleView(_ module: DashboardModule) -> some View {
        switch module {
        case .summary: summaryModule
        case .timeline: timelineModule
        case .priorities: prioritiesModule
        case .unscheduled: unscheduledModule
        case .reflectionPrompt: reflectionModule
        }
    }

    private var summaryModule: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(todaysWork.count)")
                    .font(.system(size: 40, weight: .light))
                Text(todaysWork.count == 1 ? "task today" : "tasks today")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if plannedMinutes > 0 {
                Text("\(Format.duration(minutes: plannedMinutes)) of work still planned")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if !todaysWork.isEmpty {
                ProgressView(value: Double(completedCount), total: Double(todaysWork.count))
                    .tint(Theme.accent)
                Text("\(completedCount) of \(todaysWork.count) done")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            if plannedMinutes > 6 * 60 {
                Label("That is a heavy day. Consider moving something.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var timelineModule: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "Timeline")

            if timelineEntries.isEmpty {
                emptyState("Nothing scheduled yet. Describe something below and I will find a time.")
            } else {
                VStack(spacing: 0) {
                    ForEach(timelineEntries, id: \.sortKey) { entry in
                        switch entry {
                        case .task(let task):
                            TaskRow(
                                task: task,
                                // No invented time on something that was never booked.
                                showTime: task.scheduledStart != nil,
                                onToggleComplete: { toggle(task) },
                                onStartFocus: { focusTask = task },
                                onOpen: { detailTask = task },
                                onDelete: { delete(task) }
                            )
                        case .event(let event):
                            CalendarEventRow(event: event)
                        }
                        if entry.sortKey != timelineEntries.last?.sortKey { Divider() }
                    }
                }
                .card()
            }
        }
    }

    private var prioritiesModule: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "Priorities")
            if priorities.isEmpty {
                emptyState("Nothing open.")
            } else {
                VStack(spacing: 0) {
                    ForEach(priorities) { task in
                        TaskRow(
                            task: task,
                            onToggleComplete: { toggle(task) },
                            onStartFocus: { focusTask = task },
                            onOpen: { detailTask = task },
                            onDelete: { delete(task) }
                        )
                        if task.id != priorities.last?.id { Divider() }
                    }
                }
                .card()
            }
        }
    }

    @ViewBuilder
    private var unscheduledModule: some View {
        if !unscheduled.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeading(text: "Needs scheduling")
                VStack(spacing: 0) {
                    ForEach(unscheduled) { task in
                        TaskRow(
                            task: task,
                            showTime: false,
                            onToggleComplete: { toggle(task) },
                            onOpen: { detailTask = task },
                            onDelete: { delete(task) }
                        )
                        if task.id != unscheduled.last?.id { Divider() }
                    }
                }
                .card()
            }
        }
    }

    @ViewBuilder
    private var reflectionModule: some View {
        let hasReflectedToday = reflections.contains {
            Calendar.current.isDateInToday($0.date) && $0.hasContent
        }
        if !hasReflectedToday, Calendar.current.component(.hour, from: Date()) >= 17 {
            VStack(alignment: .leading, spacing: 8) {
                Text("How did today go?")
                    .font(.headline)
                Text("A few minutes of reflection is what makes tomorrow's plan better.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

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

    /// Marks the task cancelled instead of removing it from the store. Sync never propagates
    /// deletions (SyncService.merge only inserts/updates), so a hard delete here would just
    /// reappear on the next pull from another device. Cancelled status is already filtered out
    /// of every list on this screen, so it disappears just the same.
    private func delete(_ task: TaskItem) {
        let previousStatus = task.status
        withAnimation(.snappy(duration: 0.26)) {
            task.status = .cancelled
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
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 0..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    /// Leftovers first — they are the part of the day already owed. Then today's booked work
    /// in time order, then whatever has no time, ranked by priority. Neither the leftovers nor
    /// the untimed work is slotted among the booked hours; they never claimed one.
    private var timelineEntries: [TimelineEntry] {
        let timed = (todaysTasks.map(TimelineEntry.task) + todaysEvents.map(TimelineEntry.event))
            .sorted { $0.start < $1.start }
        return carriedOver.map(TimelineEntry.task) + timed + untimedToday.map(TimelineEntry.task)
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
    }
}

private enum TimelineEntry {
    case task(TaskItem)
    case event(BusyInterval)

    var start: Date {
        switch self {
        case .task(let task): task.scheduledStart ?? .distantFuture
        case .event(let event): event.start
        }
    }

    var sortKey: String {
        switch self {
        case .task(let task): "t-\(task.id.uuidString)"
        case .event(let event): "e-\(event.id.uuidString)"
        }
    }
}
