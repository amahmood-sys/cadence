import SwiftUI
import SwiftData

/// Time-ordered task list with hairline-separated rows, 56pt time-gutter column.
/// Rows: carried-over (moss-tinted), today (time-ordered), next-up (accent-tinted), unscheduled.
struct TimeGutterView: View {
    @Query private var tasks: [TaskItem]
    @Environment(\.modelContext) private var modelContext
    let now: Date
    let calendar: Calendar
    let calendarService: CalendarService?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !carriedOverTasks.isEmpty {
                    gutterSection("CARRIED OVER", rows: carriedOverRows)
                }
                if !todayTasks.isEmpty {
                    gutterSection("TODAY", rows: todayRows)
                }
                if !untimedTasks.isEmpty {
                    gutterSection("UNSCHEDULED", rows: untimedRows)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
    }

    @ViewBuilder
    private func gutterSection(_ title: String, rows: [GutterRow]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1.3)
                .foregroundStyle(.secondary)
                .padding(.leading, 22)
                .padding(.vertical, 8)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                    if idx > 0 {
                        Divider()
                            .padding(.leading, 78)
                            .foregroundStyle(.primary.opacity(0.1))
                    }
                    gutterRowView(row)
                }
            }
        }
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private func gutterRowView(_ row: GutterRow) -> some View {
        HStack(spacing: 22) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.timeLabel)
                    .font(.system(size: 11, weight: row.isBold ? .bold : .regular, design: .monospaced))
                    .foregroundStyle(row.tintColor)
                if !row.duration.isEmpty {
                    Text(row.duration)
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 56, alignment: .topTrailing)

            VStack(alignment: .leading, spacing: 4) {
                Text(row.title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                if !row.subtitle.isEmpty {
                    Text(row.subtitle)
                        .font(.system(size: 12.5, weight: .regular, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let action = row.action {
                Button(action: action.handler) {
                    switch action {
                    case .checkbox(let done, _):
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(done ? Theme.moss : .secondary.opacity(0.5))
                            .font(.system(size: 20))
                    case .play:
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Theme.slate, in: Circle())
                    }
                }
            }
        }
        .padding(.vertical, row.isNextUp ? 14 : 12)
        .padding(.horizontal, 22)
        .background(row.backgroundColor)
        .contentShape(Rectangle())
    }

    private var carriedOverRows: [GutterRow] {
        carriedOverTasks.map { task in
            GutterRow(
                id: task.id,
                title: task.title,
                timeLabel: Format.clock(task.scheduledStart ?? now),
                duration: Format.duration(minutes: task.estimate ?? 0),
                subtitle: "carried over",
                tintColor: Theme.moss,
                backgroundColor: Theme.moss.opacity(0.07),
                isBold: true,
                isNextUp: false,
                action: .checkbox(isCompleted: task.status == .completed, handler: { toggleTask(task) })
            )
        }
    }

    private var todayRows: [GutterRow] {
        let sorted = todayTasks.sorted { ($0.scheduledStart ?? .distantPast) < ($1.scheduledStart ?? .distantPast) }
        return sorted.map { task in
            let nextUp = isNextUp(task)
            let done = task.status == .completed
            return GutterRow(
                id: task.id,
                title: task.title,
                timeLabel: Format.clock(task.scheduledStart ?? now),
                duration: Format.duration(minutes: task.estimate ?? 0),
                subtitle: done ? "" : (nextUp ? "next up" : ""),
                tintColor: nextUp ? Theme.slate : .secondary,
                backgroundColor: nextUp ? Theme.slate.opacity(0.07) : .clear,
                isBold: nextUp || (task.scheduledStart ?? .distantPast > now),
                isNextUp: nextUp,
                action: nextUp
                    ? .play(handler: { startFocus(task) })
                    : .checkbox(isCompleted: done, handler: { toggleTask(task) })
            )
        }
    }

    private var untimedRows: [GutterRow] {
        untimedTasks.map { task in
            GutterRow(
                id: task.id,
                title: task.title,
                timeLabel: "ANY",
                duration: Format.duration(minutes: task.estimate ?? 0),
                subtitle: "",
                tintColor: .secondary,
                backgroundColor: .clear,
                isBold: false,
                isNextUp: false,
                action: .checkbox(isCompleted: false, handler: { toggleTask(task) })
            )
        }
    }

    private var carriedOverTasks: [TaskItem] {
        tasks.filter { task in
            guard let start = task.scheduledStart else { return false }
            return start < calendar.startOfDay(for: now) && task.status != .completed && task.status != .cancelled
        }
    }

    private var todayTasks: [TaskItem] {
        let startOfDay = calendar.startOfDay(for: now)
        return tasks.filter { task in
            guard let start = task.scheduledStart else { return false }
            return calendar.isDate(start, inSameDayAs: startOfDay) && task.status != .completed && task.status != .cancelled
        }
    }

    private var untimedTasks: [TaskItem] {
        tasks
            .filter { $0.scheduledStart == nil && $0.status != .completed && $0.status != .cancelled }
            .sorted { $0.importance.rawValue > $1.importance.rawValue }
    }

    private func isNextUp(_ task: TaskItem) -> Bool {
        guard let start = task.scheduledStart, let end = task.scheduledEnd else { return false }
        return start <= now && now < end
    }

    private func toggleTask(_ task: TaskItem) {
        withAnimation(.snappy(duration: 0.28)) {
            task.status = task.status == .completed ? .scheduled : .completed
        }
        try? modelContext.save()
    }

    private func startFocus(_ task: TaskItem) {
        // Trigger focus flow
    }
}

struct GutterRow {
    let id: UUID
    let title: String
    let timeLabel: String
    let duration: String
    let subtitle: String
    let tintColor: Color
    let backgroundColor: Color
    let isBold: Bool
    let isNextUp: Bool
    let action: RowAction?

    enum RowAction {
        case checkbox(isCompleted: Bool, handler: () -> Void)
        case play(handler: () -> Void)

        var handler: () -> Void {
            switch self {
            case .checkbox(_, let h), .play(let h):
                return h
            }
        }
    }
}

#Preview {
    TimeGutterView(now: Date(), calendar: .current, calendarService: nil)
        .modelContainer(for: TaskItem.self, inMemory: true)
}
