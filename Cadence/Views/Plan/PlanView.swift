import SwiftUI
import SwiftData

struct PlanView: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(UndoCenter.self) private var undo
    @Query private var tasks: [TaskItem]

    @State private var selectedDay = Calendar.current.startOfDay(for: Date())

    private var week: [Date] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private func tasks(on day: Date) -> [TaskItem] {
        tasks
            .filter { task in
                guard let start = task.scheduledStart, task.status != .cancelled else { return false }
                return Calendar.current.isDate(start, inSameDayAs: day)
            }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
    }

    private var deadlines: [TaskItem] {
        tasks
            .filter { $0.status.isOpen && $0.dueDate != nil }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    /// Leftover work isn't pinned to any day in the week strip, so it only makes sense to show
    /// while today is the one selected — surfacing it under a different day would misrepresent
    /// it as belonging there.
    private var isViewingToday: Bool { Calendar.current.isDate(selectedDay, inSameDayAs: Date()) }
    private var carriedOverTasks: [TaskItem] { TodayWorkList(tasks: tasks).carriedOver }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    weekStrip
                    if isViewingToday, !carriedOverTasks.isEmpty { carriedOverSection }
                    dayDetail
                    if !deadlines.isEmpty { deadlineList }
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .navigationTitle("Plan")
            .toolbar { ToolbarItem(placement: .primaryAction) { SettingsButton() } }
        }
        .onAppear { calendarService.refresh(from: Date()) }
    }

    private var weekStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(week, id: \.self) { day in
                    let isSelected = Calendar.current.isDate(day, inSameDayAs: selectedDay)
                    let load = tasks(on: day).reduce(0) { $0 + ($1.estimate ?? 0) }

                    Button {
                        selectedDay = day
                    } label: {
                        VStack(spacing: 6) {
                            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.caption)
                                .foregroundStyle(isSelected ? .white : .secondary)
                            Text(day.formatted(.dateTime.day()))
                                .font(.title3)
                                .fontWeight(.medium)
                                .foregroundStyle(isSelected ? .white : .primary)
                            Text(load > 0 ? Format.duration(minutes: load) : "—")
                                .font(.caption2)
                                .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.tertiary))
                        }
                        .frame(width: 64)
                        .padding(.vertical, 12)
                        .background(
                            isSelected ? Theme.accent : Theme.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var carriedOverSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "Carried over")
            VStack(spacing: 0) {
                ForEach(carriedOverTasks) { task in
                    TaskRow(task: task, onToggleComplete: { toggle(task) })
                    if task.id != carriedOverTasks.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    private var dayDetail: some View {
        let dayTasks = tasks(on: selectedDay)
        let events = calendarService.events(on: selectedDay)
        let total = dayTasks.reduce(0) { $0 + ($1.estimate ?? 0) }

        return VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: Format.relativeDay(selectedDay))

            if total > 0 {
                Text("\(Format.duration(minutes: total)) of planned work")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if dayTasks.isEmpty && events.isEmpty {
                Text("Nothing on this day.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
            } else {
                VStack(spacing: 0) {
                    ForEach(events) { event in
                        CalendarEventRow(event: event)
                        Divider()
                    }
                    ForEach(dayTasks) { task in
                        TaskRow(task: task, onToggleComplete: { toggle(task) })
                        if task.id != dayTasks.last?.id { Divider() }
                    }
                }
                .card()
            }
        }
    }

    private var deadlineList: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "Deadlines")
            VStack(spacing: 0) {
                ForEach(deadlines) { task in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.title).font(.subheadline)
                            Text(task.category.label)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        if let due = task.dueDate {
                            Text(Format.relativeDay(due))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                    if task.id != deadlines.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    private func toggle(_ task: TaskItem) {
        let wasCompleted = task.status == .completed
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
        }
    }
}
