import SwiftUI
import WidgetKit

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: Date(), snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        let snapshot = context.isPreview ? .preview : WidgetSnapshotStore.read().current(at: Date())
        completion(TodayEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let stored = WidgetSnapshotStore.read()
        let now = Date()
        let snapshot = stored.current(at: now)

        // Refresh when the current block ends so "next up" rolls over on its own, rather
        // than waiting for the app to be opened. Falls back to a periodic nudge on an empty day.
        var refreshPoints = snapshot.unfinished
            .compactMap(\.end)
            .filter { $0 > now }
            .prefix(4)
            .map { $0.addingTimeInterval(60) }

        if refreshPoints.isEmpty {
            refreshPoints = [now.addingTimeInterval(60 * 30)]
        }

        // Midnight starts the next day's list, whether or not the app has run since.
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))
        if let midnight { refreshPoints.append(midnight) }

        let entries = [TodayEntry(date: now, snapshot: snapshot)]
        completion(Timeline(entries: entries, policy: .after(refreshPoints.min() ?? now.addingTimeInterval(1800))))
    }
}

struct TodayScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CadenceTodaySchedule", provider: TodayProvider()) { entry in
            TodayWidgetView(snapshot: entry.snapshot, now: entry.date)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("What's next on your schedule.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .systemExtraLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot
    let now: Date

    private var upcoming: [WidgetSnapshot.Entry] { snapshot.unfinished }

    /// True once a slot has been and gone with the task still open. Never true for work that
    /// was never booked — there is no deadline for it to have missed.
    private func isLate(_ entry: WidgetSnapshot.Entry) -> Bool {
        guard let end = entry.end else { return false }
        return end <= now
    }

    /// Carried-over work names its day: a bare "1:30 PM" on something from Thursday reads as
    /// today and makes the list look wrong. Unbooked work says so instead of being given an
    /// invented time.
    private func timeLabel(_ entry: WidgetSnapshot.Entry) -> String {
        guard let start = entry.start else { return "Anytime" }
        let time = start.formatted(date: .omitted, time: .shortened)
        guard !Calendar.current.isDate(start, inSameDayAs: now) else { return time }
        return "\(start.formatted(.dateTime.weekday(.abbreviated))) · \(time)"
    }

    private var visibleCount: Int {
        switch family {
        case .systemSmall: 1
        case .systemMedium: 3
        case .systemLarge: 7
        default: 12
        }
    }

    var body: some View {
        // The widget opens the app on a tap; only each row's circle is its own target, which
        // completes the task in place.
        Group {
            switch family {
            case .accessoryCircular: lockCircular
            case .accessoryRectangular: lockRectangular
            case .accessoryInline: lockInline
            default:
                if upcoming.isEmpty { emptyState } else { content }
            }
        }
        .fontDesign(.rounded)
        .widgetURL(URL(string: "cadence://today"))
    }

    // MARK: - Lock Screen

    /// Done out of planned today, as a ring. Lock Screen widgets are tinted by the system, so
    /// this sticks to shapes and text with no color of its own.
    private var lockCircular: some View {
        Gauge(value: Double(snapshot.completedToday), in: 0...Double(max(1, snapshot.plannedToday))) {
            Text("Done")
        } currentValueLabel: {
            Text("\(snapshot.completedToday)")
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private var lockRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let next = upcoming.first {
                Text(timeLabel(next))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(next.title)
                    .font(.headline)
                    .lineLimit(2)
            } else {
                Text(snapshot.plannedToday > 0 ? "All done." : "Nothing planned.")
                    .font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lockInline: some View {
        Text(upcoming.first.map { "\(timeLabel($0)) \($0.title)" } ?? "Nothing planned")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 4 : 8) {
            header

            ForEach(upcoming.prefix(visibleCount)) { entry in
                row(entry)
            }

            if family != .systemSmall {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack {
            // "NEXT" over something whose time already passed would be a lie, and the small
            // widget only ever shows that one row.
            Text(family == .systemSmall
                 ? (upcoming.first.map(isLate) == true ? "STILL OPEN" : "NEXT")
                 : "TODAY")
                .font(.caption2)
                .fontWeight(.semibold)
                .kerning(0.8)
                .foregroundStyle(.secondary)
            Spacer()
            if snapshot.plannedToday > 0, family != .systemSmall {
                Text("\(snapshot.completedToday)/\(snapshot.plannedToday)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ entry: WidgetSnapshot.Entry) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button(intent: CompleteTaskIntent(taskID: entry.id)) {
                Image(systemName: "circle")
                    .font(family == .systemSmall ? .title3 : .body)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Complete \(entry.title)")
            rowText(entry)
        }
    }

    private func rowText(_ entry: WidgetSnapshot.Entry) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(timeLabel(entry))
                .font(family == .systemSmall ? .caption : .caption2)
                // Tinted, not labelled "overdue" — it needs to read as still yours to
                // do, not as a telling-off.
                .foregroundStyle(isLate(entry) ? Color.orange : Color.secondary)
            Text(entry.title)
                .font(family == .systemSmall ? .headline : .subheadline)
                .fontWeight(.medium)
                .lineLimit(family == .systemSmall ? 3 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("TODAY")
                .font(.caption2)
                .fontWeight(.semibold)
                .kerning(0.8)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(snapshot.plannedToday > 0 ? "All done." : "Nothing scheduled.")
                .font(.headline)
                .fontWeight(.medium)
            Text(snapshot.plannedToday > 0 ? "Enjoy the rest of it." : "Open Cadence to plan something.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension WidgetSnapshot {
    static let preview = WidgetSnapshot(
        generatedAt: Date(),
        entries: [
            .init(id: UUID(), title: "Statistics assignment", start: Date().addingTimeInterval(1800), end: Date().addingTimeInterval(7200), category: "Study", isCompleted: false),
            .init(id: UUID(), title: "Build the landing page", start: Date().addingTimeInterval(9000), end: Date().addingTimeInterval(14400), category: "Creative", isCompleted: false),
            .init(id: UUID(), title: "Gym", start: Date().addingTimeInterval(21600), end: Date().addingTimeInterval(25200), category: "Fitness", isCompleted: false),
        ],
        completedToday: 1,
        plannedToday: 4,
        remainingMinutes: 210
    )
}
