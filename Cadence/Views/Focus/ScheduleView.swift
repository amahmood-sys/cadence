import SwiftUI
import SwiftData

/// Everything scheduled, across every day — not just today. `TodayView` only ever shows today's
/// slice of the day, so a task booked for tomorrow (or any later day) had no home to be seen in
/// until you happened to open Focus, which ranked candidates by priority rather than by when
/// they're actually booked. This is that home: grouped by day, chronological, tap a task to open
/// it — starting a focus session happens from there, via the same "Focus" action `TodayView`'s
/// task detail already offers.
struct ScheduleView: View {
    @Query private var tasks: [TaskItem]
    @State private var detailTask: TaskItem?
    @State private var focusTask: TaskItem?

    private let calendar = Calendar.current

    private var scheduled: [TaskItem] {
        tasks
            .filter { $0.status.isOpen && $0.scheduledStart != nil }
            .sorted { $0.scheduledStart! < $1.scheduledStart! }
    }

    private var groups: [(day: Date, tasks: [TaskItem])] {
        let grouped = Dictionary(grouping: scheduled) { calendar.startOfDay(for: $0.scheduledStart!) }
        return grouped.keys.sorted().map { day in (day, grouped[day]!) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if scheduled.isEmpty {
                        emptyState
                    } else {
                        ForEach(groups, id: \.day) { group in
                            daySection(group.day, group.tasks)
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
            Text("Nothing scheduled")
                .font(.headline)
            Text("Give a task a time from Day or its own detail screen, and it shows up here — today's, tomorrow's, and every day after.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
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

                    if task.id != tasks.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    private func row(_ task: TaskItem) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.clock(task.scheduledStart!))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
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
    }
}
