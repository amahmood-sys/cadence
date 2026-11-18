import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(UndoCenter.self) private var undo
    @Environment(FocusSessionController.self) private var session
    @Query private var tasks: [TaskItem]
    @Query private var preferenceRecords: [Preferences]

    @State private var focusTask: TaskItem?
    @State private var detailTask: TaskItem?
    @State private var rescheduling: [TaskItem]?

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }
    private var actions: TaskActions {
        TaskActions(context: context, undo: undo, session: session, calendarService: calendarService, preferences: preferences)
    }

    var body: some View {
        // Read once per render — the list, the banner and the empty check all start from it.
        let now = Date()
        let work = TodayWorkList(tasks: tasks, now: now)
        let events = calendarService.events(on: now)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(now)

                    if let next = nextTask(in: work, now: now) {
                        nextBanner(next)
                            .padding(.top, 28)
                    }

                    let slipped = work.carriedOver.filter { $0.status.isOpen }
                    if !slipped.isEmpty {
                        Button { rescheduling = slipped } label: {
                            Label(
                                slipped.count == 1 ? "1 from earlier · find a new time" : "\(slipped.count) from earlier · find new times",
                                systemImage: "arrow.uturn.forward"
                            )
                            .font(.footnote.weight(.semibold))
                            .frame(minHeight: 44)
                        }
                        .padding(.top, 20)
                    }

                    if work.all.isEmpty && events.isEmpty {
                        Text("Nothing planned today.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 120)
                    } else {
                        list(work, events: events, now: now)
                            .padding(.top, 28)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
            }
            // Clears the floating + and tab bar, matching RootView's own overlay clearance.
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 130) }
            .background(Theme.canvas)
            .dismissKeyboardOnTap()
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(item: $focusTask) { task in
            FocusSessionView(task: task)
        }
        .sheet(item: $detailTask) { task in
            TaskDetailView(task: task) { focusTask = task }
        }
        .sheet(isPresented: Binding(get: { rescheduling != nil }, set: { if !$0 { rescheduling = nil } })) {
            RescheduleSheet(tasks: rescheduling ?? [])
        }
    }

    // MARK: - Layout

    private func header(_ now: Date) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("Today")
                    .font(.title)
                    .fontWeight(.bold)
            }
            Spacer()
            SettingsButton()
        }
    }

    /// What's happening now, or failing that the next booked block. Nothing here for work with
    /// no time on it — there's nothing to be "next" about.
    private func nextTask(in work: TodayWorkList, now: Date) -> TaskItem? {
        (work.carriedOver + work.scheduledToday)
            .filter { $0.status.isOpen && ($0.scheduledEnd ?? $0.scheduledStart ?? .distantPast) > now }
            .min { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
    }

    private func nextBanner(_ task: TaskItem) -> some View {
        let running = session.isActive && session.task?.id == task.id
        return HStack(spacing: 12) {
            (Text("Next: ").fontWeight(.bold).foregroundStyle(Theme.accent)
                + Text(task.title)
                + Text(timeRange(task)))
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button { focusTask = task } label: {
                Text(running ? "Open" : "Start")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func timeRange(_ task: TaskItem) -> String {
        guard let start = task.scheduledStart, let end = task.scheduledEnd else { return "" }
        return ", \(Format.clock(start)) – \(Format.clock(end))"
    }

    private enum Entry: Identifiable {
        case task(TaskItem, subtitle: String?)
        case event(BusyInterval)

        var id: UUID {
            switch self {
            case .task(let t, _): t.id
            case .event(let e): e.id
            }
        }

        var start: Date {
            switch self {
            case .task(let t, _): t.scheduledStart ?? .distantFuture
            case .event(let e): e.start
            }
        }
    }

    private func list(_ work: TodayWorkList, events: [BusyInterval], now: Date) -> some View {
        let nextID = nextTask(in: work, now: now)?.id
        let yesterdayish: (TaskItem) -> String = { task in
            guard let start = task.scheduledStart else { return "From earlier" }
            return Calendar.current.isDateInYesterday(start)
                ? "From yesterday"
                : "From \(start.formatted(.dateTime.weekday(.abbreviated)))"
        }
        let timed = (work.carriedOver.map { Entry.task($0, subtitle: yesterdayish($0)) }
            + work.scheduledToday.map { Entry.task($0, subtitle: nil) }
            + events.map(Entry.event))
        // Carried-over work leads (it's the oldest); everything else is by the clock.
        let carried = timed.prefix(work.carriedOver.count)
        let rest = timed.dropFirst(work.carriedOver.count).sorted { $0.start < $1.start }

        return VStack(spacing: 0) {
            ForEach(Array(carried) + rest) { entry in
                switch entry {
                case .task(let task, let subtitle):
                    row(task, subtitle: subtitle, isNext: task.id == nextID)
                case .event(let event):
                    DayRow(
                        time: Format.clock(event.start),
                        title: event.title,
                        subtitle: "Calendar",
                        isDone: calendarService.isDone(event),
                        onToggle: { calendarService.toggleDone(event) },
                        onDelete: { calendarService.hide(event) },
                        deleteLabel: "Hide"
                    )
                }
            }
            ForEach(work.untimedToday.sorted { $0.importance.rawValue > $1.importance.rawValue }) { task in
                row(task, subtitle: nil, isNext: false, timeLabel: "Anytime")
            }
        }
    }

    private func row(_ task: TaskItem, subtitle: String?, isNext: Bool, timeLabel: String? = nil) -> some View {
        DayRow(
            time: timeLabel ?? Format.clock(task.scheduledStart ?? Date()),
            title: task.title,
            subtitle: subtitle,
            isNext: isNext,
            isDone: task.status == .completed,
            onToggle: { actions.toggle(task) },
            onOpen: { detailTask = task },
            onDelete: { actions.delete(task) }
        )
    }
}
