import SwiftUI
import SwiftData

/// Browsable archive plus locally-computed trends. Everything on this screen is derived on
/// device — none of it requires the AI layer to be switched on.
struct ReflectionHistoryView: View {
    @Query(sort: \Reflection.date, order: .reverse) private var reflections: [Reflection]
    @Query private var tasks: [TaskItem]

    @State private var selected: Reflection?

    private var written: [Reflection] { reflections.filter(\.hasContent) }

    private var trends: ReflectionTrends {
        ReflectionTrends.build(
            reflections: written,
            tasks: tasks,
            profile: ProductivityProfile.build(from: tasks)
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if written.isEmpty {
                    emptyState
                } else {
                    // Read once — `trends` reruns two O(n) builds from scratch on every
                    // access, and this screen reads it across three separate sections.
                    let trends = trends
                    dayStrip
                    summary(trends)
                    completionTrend(trends)
                    themes(trends)
                    archive
                }
            }
            .padding(Theme.gutter)
        }
        .background(Theme.canvas)
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { reflection in
            ReflectionDetailView(reflection: reflection)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No reflections yet")
                .font(.headline)
            Text("Write a few and patterns across days will show up here. This page is computed on your device and works with the AI layer switched off.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Fortnight at a glance — ticks show which days have an entry, so gaps are visible
    /// without being scolded about.
    private var dayStrip: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = (0..<14).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
        let filled = Set(written.map { calendar.startOfDay(for: $0.date) })

        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(days, id: \.self) { day in
                        VStack(spacing: 6) {
                            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(day.formatted(.dateTime.day()))
                                .font(.footnote)
                                .fontWeight(.medium)
                            Group {
                                if filled.contains(day) {
                                    Image(systemName: "checkmark")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(Theme.accent)
                                } else {
                                    Circle()
                                        .fill(.quaternary)
                                        .frame(width: 4, height: 4)
                                }
                            }
                            .frame(height: 12)
                        }
                        .frame(width: 34)
                        .id(day)
                    }
                }
                .padding(.horizontal, 2)
            }
            .onAppear { proxy.scrollTo(today, anchor: .trailing) }
        }
    }

    private func summary(_ trends: ReflectionTrends) -> some View {
        HStack(spacing: 12) {
            stat("\(trends.reflectionCount)", written.count == 1 ? "entry" : "entries")
            if trends.streak >= 2 {
                stat("\(trends.streak)", "day streak")
            }
            if let latest = trends.weeklyCompletion.last {
                stat("\(Int((latest.rate * 100).rounded()))%", "this week")
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title2)
                .fontWeight(.medium)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func completionTrend(_ trends: ReflectionTrends) -> some View {
        let weeks = trends.weeklyCompletion
        if weeks.count >= 2 {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(text: "Task completion by week")
                VStack(spacing: 10) {
                    ForEach(weeks, id: \.weekStart) { week in
                        HStack(spacing: 10) {
                            Text(week.weekStart.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .leading)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Theme.canvas)
                                    Capsule()
                                        .fill(Theme.accent)
                                        .frame(width: max(4, geo.size.width * week.rate))
                                }
                            }
                            .frame(height: 10)

                            Text("\(Int((week.rate * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 40, alignment: .trailing)
                        }
                    }
                }
                .card()
            }
        }
    }

    @ViewBuilder
    private func themes(_ trends: ReflectionTrends) -> some View {
        if !trends.themes.isEmpty || !trends.estimationNotes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeading(text: "Recurring")
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(trends.themes) { theme in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(theme.label)
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text("Mentioned on \(theme.count) days")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(trends.estimationNotes, id: \.self) { note in
                        Text(note)
                            .font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()

                Text("Counted on this device from your own words. Only these summaries are ever shared with the AI — never the entries themselves.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var archive: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "All entries")
            VStack(spacing: 0) {
                ForEach(written) { reflection in
                    Button {
                        selected = reflection
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(reflection.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if reflection.hasAnalysis {
                                    Image(systemName: "sparkles")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Text(reflection.timeOfDayTitle)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                            Text(preview(reflection))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if reflection.id != written.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    private func preview(_ reflection: Reflection) -> String {
        reflection.summaryChips.first
            ?? reflection.answeredPrompts.first { !$0.answer.isEmpty }?.answer
            ?? "—"
    }
}
