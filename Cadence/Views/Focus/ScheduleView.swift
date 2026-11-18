import SwiftUI
import SwiftData

/// Planning, one day at a time: pick a day from the week strip, see its dial and its list. Work
/// with no time on it has no day to live under, so it gets its own trailing section instead of
/// being dropped.
struct ScheduleView: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(UndoCenter.self) private var undo
    @Environment(FocusSessionController.self) private var session
    @Query private var tasks: [TaskItem]
    @Query private var preferenceRecords: [Preferences]
    @State private var detailTask: TaskItem?
    @State private var focusTask: TaskItem?
    @State private var showReminderImport = false
    @State private var selectedDay = Calendar.current.startOfDay(for: Date())

    private let calendar = Calendar.current
    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }
    private var actions: TaskActions {
        TaskActions(context: context, undo: undo, session: session, calendarService: calendarService, preferences: preferences)
    }

    private var dayTasks: [TaskItem] {
        tasks
            .filter { task in
                guard task.status != .cancelled, let start = task.scheduledStart else { return false }
                return calendar.isDate(start, inSameDayAs: selectedDay)
            }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
    }

    /// Open tasks with no time at all.
    private var unscheduled: [TaskItem] {
        tasks
            .filter { $0.status.isOpen && $0.scheduledStart == nil }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private var weekDays: [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: selectedDay)?.start ?? selectedDay
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .bottom) {
                        Text("Schedule")
                            .font(.title)
                            .fontWeight(.bold)
                        Spacer()
                        Text(selectedDay.formatted(.dateTime.month(.wide)))
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }

                    weekStrip
                        .padding(.top, 16)

                    TimeDialView(day: selectedDay, calendar: calendar)
                        .padding(.top, 12)

                    VStack(spacing: 0) {
                        ForEach(dayTasks) { task in
                            DayRow(
                                // Not force-unwrapped: "Remove the time" re-renders this row with
                                // the time already nil, a beat before the list drops it.
                                time: task.scheduledStart.map(Format.clock) ?? "",
                                title: task.title,
                                isDone: task.status == .completed,
                                onToggle: { actions.toggle(task) },
                                onOpen: { detailTask = task },
                                onDelete: { actions.delete(task) }
                            )
                        }
                        if dayTasks.isEmpty {
                            Text("Nothing planned this day.")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        }
                    }
                    .padding(.top, 16)

                    if !unscheduled.isEmpty {
                        Text("No time set")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.top, 20)
                        VStack(spacing: 0) {
                            ForEach(unscheduled) { task in
                                DayRow(
                                    time: "Anytime",
                                    title: task.title,
                                    onToggle: { actions.toggle(task) },
                                    onOpen: { detailTask = task },
                                    onDelete: { actions.delete(task) }
                                )
                            }
                        }
                    }

                    Button { showReminderImport = true } label: {
                        Label("Bring in from Reminders", systemImage: "checklist")
                            .font(.footnote.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .padding(.top, 12)
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
            }
            // Clears the floating + and tab bar, matching RootView's own overlay clearance.
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 130) }
            .background(Theme.canvas)
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(item: $detailTask) { task in
            TaskDetailView(task: task) { focusTask = task }
        }
        .fullScreenCover(item: $focusTask) { task in
            FocusSessionView(task: task)
        }
        .sheet(isPresented: $showReminderImport) {
            ReminderImportView()
        }
    }

    private var weekStrip: some View {
        HStack(spacing: 4) {
            ForEach(weekDays, id: \.self) { day in
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selectedDay = calendar.startOfDay(for: day) }
                } label: {
                    VStack(spacing: 2) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.footnote)
                            .foregroundStyle(isSelected ? Theme.onAccent : .secondary)
                        Text(day.formatted(.dateTime.day()))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(isSelected ? Theme.onAccent : .primary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(isSelected ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, -8)
        // Swipe the strip to move a week at a time.
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let step = value.translation.width < 0 ? 7 : -7
                if let next = calendar.date(byAdding: .day, value: step, to: selectedDay) {
                    withAnimation(.snappy(duration: 0.2)) { selectedDay = next }
                }
            }
        )
    }
}
