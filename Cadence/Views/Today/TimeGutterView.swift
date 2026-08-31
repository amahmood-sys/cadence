import SwiftUI
import SwiftData

/// Time-ordered task list with hairline-separated rows, 56pt time-gutter column.
/// Rows: carried-over (moss-tinted), today (tasks + calendar events + free slots), unscheduled.
struct TimeGutterView: View {
    @Query private var tasks: [TaskItem]
    @Query private var preferenceRecords: [Preferences]
    @Environment(\.modelContext) private var modelContext
    let now: Date
    let calendar: Calendar
    let calendarService: CalendarService?
    var onToggleComplete: (TaskItem) -> Void = { _ in }
    var onStartFocus: (TaskItem) -> Void = { _ in }
    var onOpenDetail: (TaskItem) -> Void = { _ in }
    var onDelete: (TaskItem) -> Void = { _ in }

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !carriedOverTasks.isEmpty {
                    gutterSection("CARRIED OVER", rows: carriedOverRows)
                }
                if !todayRows.isEmpty {
                    gutterSection("TODAY", rows: todayRows)
                }
                if !untimedTasks.isEmpty {
                    gutterSection("UNSCHEDULED", rows: untimedRows)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        // Clears the floating FAB and tab bar, matching the 130pt clearance RootView already
        // uses for its own floating overlays over the same chrome.
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 130) }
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
                    .font(.system(size: row.isFreeSlot ? 12 : 17, weight: row.isFreeSlot ? .semibold : .semibold, design: row.isFreeSlot ? .monospaced : .rounded))
                    .strikethrough(row.isCompleted, color: .secondary)
                    .foregroundStyle(row.isCompleted ? .secondary : .primary)
                    .tracking(row.isFreeSlot ? 0.6 : 0)
                if !row.subtitle.isEmpty {
                    Text(row.subtitle)
                        .font(.system(size: row.isFreeSlot ? 10 : 12.5, weight: .regular, design: row.isFreeSlot ? .monospaced : .rounded))
                        .foregroundStyle(.secondary)
                        .tracking(row.isFreeSlot ? 0.4 : 0)
                }
            }
            .opacity(row.isCompleted ? 0.4 : 1)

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
        .overlay(alignment: .top) {
            if row.isFreeSlot {
                Rectangle()
                    .fill(Theme.moss.opacity(0.4))
                    .frame(height: 1)
                    .overlay(dashedLine)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if row.isFreeSlot {
                row.action?.handler()
            } else if let task = row.task {
                onOpenDetail(task)
            }
        }
        // This VStack of rows isn't a List, so .swipeActions has no effect here — a context
        // menu is the reliable equivalent in a plain ScrollView.
        .contextMenu {
            if let task = row.task {
                Button(role: .destructive) { onDelete(task) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private var dashedLine: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: geo.size.width, y: 0))
            }
            .stroke(Theme.moss.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .frame(height: 1)
    }

    // MARK: - Rows

    private var carriedOverRows: [GutterRow] {
        carriedOverTasks.map { task in
            GutterRow(
                id: task.id,
                task: task,
                title: task.title,
                timeLabel: Format.clock(task.scheduledStart ?? now),
                duration: Format.duration(minutes: task.estimate ?? 0),
                subtitle: "carried over",
                tintColor: Theme.moss,
                backgroundColor: Theme.moss.opacity(0.07),
                isBold: true,
                isNextUp: false,
                isCompleted: task.status == .completed,
                isFreeSlot: false,
                action: .checkbox(isCompleted: task.status == .completed, handler: { onToggleComplete(task) })
            )
        }
    }

    /// Merges scheduled tasks and calendar events in time order, then fills gaps of 45+ minutes
    /// with a free-slot row — surfacing the untimed task most likely to fit there.
    private var todayRows: [GutterRow] {
        enum Entry {
            case task(TaskItem)
            case event(BusyInterval)
            var start: Date {
                switch self {
                case .task(let t): t.scheduledStart ?? .distantFuture
                case .event(let e): e.start
                }
            }
            var end: Date {
                switch self {
                case .task(let t): t.scheduledEnd ?? t.scheduledStart ?? .distantFuture
                case .event(let e): e.end
                }
            }
        }

        let entries = (todayTasks.map(Entry.task) + todaysEvents.map(Entry.event))
            .sorted { $0.start < $1.start }

        var rows: [GutterRow] = []
        var remainingUntimed = untimedTasks
        var cursor = workdayStart

        for entry in entries {
            if entry.start.timeIntervalSince(cursor) >= 45 * 60 {
                rows.append(freeSlotRow(from: cursor, to: entry.start, candidates: &remainingUntimed))
            }
            switch entry {
            case .task(let task):
                rows.append(taskRow(task))
            case .event(let event):
                rows.append(calendarRow(event))
            }
            cursor = max(cursor, entry.end)
        }

        if workdayEnd.timeIntervalSince(cursor) >= 45 * 60 {
            rows.append(freeSlotRow(from: cursor, to: workdayEnd, candidates: &remainingUntimed))
        }

        return rows
    }

    private func taskRow(_ task: TaskItem) -> GutterRow {
        let done = task.status == .completed
        // A completed task can still fall inside its own scheduled window; it should read as
        // done, not as something still waiting to be started.
        let nextUp = !done && isNextUp(task)
        return GutterRow(
            id: task.id,
            task: task,
            title: task.title,
            timeLabel: Format.clock(task.scheduledStart ?? now),
            duration: Format.duration(minutes: task.estimate ?? 0),
            subtitle: done ? "" : (nextUp ? "next up" : ""),
            tintColor: nextUp ? Theme.slate : .secondary,
            backgroundColor: nextUp ? Theme.slate.opacity(0.07) : .clear,
            isBold: nextUp || (task.scheduledStart ?? .distantPast > now),
            isNextUp: nextUp,
            isCompleted: done,
            isFreeSlot: false,
            action: nextUp
                ? .play(handler: { onStartFocus(task) })
                : .checkbox(isCompleted: done, handler: { onToggleComplete(task) })
        )
    }

    private func calendarRow(_ event: BusyInterval) -> GutterRow {
        GutterRow(
            id: event.id,
            task: nil,
            title: event.title,
            timeLabel: Format.clock(event.start),
            duration: "",
            subtitle: "CALENDAR · \(Format.duration(minutes: Int(event.end.timeIntervalSince(event.start) / 60)))",
            tintColor: .secondary,
            backgroundColor: Color.primary.opacity(0.03),
            isBold: false,
            isNextUp: false,
            isCompleted: false,
            isFreeSlot: false,
            action: nil
        )
    }

    /// Picks the best-fitting untimed task for a gap — the longest one that still fits, so the
    /// slot isn't wasted on something far shorter than the room available.
    private func freeSlotRow(from start: Date, to end: Date, candidates: inout [TaskItem]) -> GutterRow {
        let minutes = Int(end.timeIntervalSince(start) / 60)
        let fittingIndices = candidates.indices.filter { index in
            guard let estimate = candidates[index].estimate else { return false }
            return estimate <= minutes
        }
        let fitIndex = fittingIndices.max { candidates[$0].estimate ?? 0 < candidates[$1].estimate ?? 0 }

        let fitting = fitIndex.map { candidates[$0] }
        if let fitIndex { candidates.remove(at: fitIndex) }

        return GutterRow(
            id: UUID(),
            task: nil,
            title: "\(Format.duration(minutes: minutes)) FREE",
            timeLabel: Format.clock(start),
            duration: "",
            subtitle: fitting.map { "FITS \"\($0.title.uppercased())\"" } ?? "NOTHING SCHEDULED",
            tintColor: Theme.moss,
            backgroundColor: .clear,
            isBold: false,
            isNextUp: false,
            isCompleted: false,
            isFreeSlot: true,
            action: fitting.map { task in
                .checkbox(isCompleted: false, handler: { bookIntoSlot(task, start: start, end: end) })
            }
        )
    }

    private var untimedRows: [GutterRow] {
        untimedTasks.map { task in
            let done = task.status == .completed
            return GutterRow(
                id: task.id,
                task: task,
                title: task.title,
                timeLabel: "ANY",
                duration: Format.duration(minutes: task.estimate ?? 0),
                subtitle: "",
                tintColor: .secondary,
                backgroundColor: .clear,
                isBold: false,
                isNextUp: false,
                isCompleted: done,
                isFreeSlot: false,
                action: .checkbox(isCompleted: done, handler: { onToggleComplete(task) })
            )
        }
    }

    // MARK: - Data

    /// Marking a task done should gray it out in place, not erase it — but only for the rest of
    /// the day it was finished on. Without the `completedAt` scoping, a task completed weeks ago
    /// would resurface in "carried over"/"unscheduled" forever, since those lists have no other
    /// date boundary to age it out.
    private func isVisibleDespiteCompletion(_ task: TaskItem) -> Bool {
        guard task.status == .completed, let completedAt = task.completedAt else { return false }
        return calendar.isDate(completedAt, inSameDayAs: now)
    }

    private func isShowable(_ task: TaskItem) -> Bool {
        task.status != .cancelled && (task.status != .completed || isVisibleDespiteCompletion(task))
    }

    private var carriedOverTasks: [TaskItem] {
        tasks.filter { task in
            guard let start = task.scheduledStart else { return false }
            return start < calendar.startOfDay(for: now) && isShowable(task)
        }
    }

    private var todayTasks: [TaskItem] {
        let startOfDay = calendar.startOfDay(for: now)
        return tasks.filter { task in
            guard let start = task.scheduledStart else { return false }
            return calendar.isDate(start, inSameDayAs: startOfDay) && isShowable(task)
        }
    }

    private var todaysEvents: [BusyInterval] {
        calendarService?.events(on: now) ?? []
    }

    private var untimedTasks: [TaskItem] {
        tasks
            .filter { $0.scheduledStart == nil && isShowable($0) }
            .sorted { $0.importance.rawValue > $1.importance.rawValue }
    }

    private var workdayStart: Date {
        calendar.date(bySettingHour: preferences.workdayStart.hour ?? 9, minute: preferences.workdayStart.minute ?? 0, second: 0, of: now) ?? now
    }

    private var workdayEnd: Date {
        calendar.date(bySettingHour: preferences.workdayEnd.hour ?? 21, minute: preferences.workdayEnd.minute ?? 0, second: 0, of: now) ?? now
    }

    private func isNextUp(_ task: TaskItem) -> Bool {
        guard let start = task.scheduledStart, let end = task.scheduledEnd else { return false }
        return start <= now && now < end
    }

    private func bookIntoSlot(_ task: TaskItem, start: Date, end: Date) {
        guard let minutes = task.estimate else { return }
        withAnimation(.snappy(duration: 0.28)) {
            task.schedule(start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)))
        }
        try? modelContext.save()
    }
}

struct GutterRow {
    let id: UUID
    let task: TaskItem?
    let title: String
    let timeLabel: String
    let duration: String
    let subtitle: String
    let tintColor: Color
    let backgroundColor: Color
    let isBold: Bool
    let isNextUp: Bool
    let isCompleted: Bool
    let isFreeSlot: Bool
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
