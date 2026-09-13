import SwiftUI
import SwiftData

struct HabitsListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Habit.createdAt) private var habits: [Habit]

    @State private var showComposer = false
    @State private var selected: Habit?

    private let calendar = Calendar.current

    private var active: [Habit] { habits.filter { !$0.archived } }
    private var archived: [Habit] { habits.filter(\.archived) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if habits.isEmpty {
                        emptyState
                    } else {
                        if !active.isEmpty {
                            section(title: "Active", habits: active)
                        }
                        if !archived.isEmpty {
                            section(title: "Archived", habits: archived)
                        }
                    }
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .navigationTitle("Habits")
            .sheet(isPresented: $showComposer) {
                HabitComposerView(habit: nil)
            }
            .sheet(item: $selected) { habit in
                HabitDetailView(habit: habit)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No habits yet")
                .font(.headline)
            Text("Add something you're trying to keep up with. Check today's box right here — open the calendar only when you need to fill in a day you missed.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func section(title: String, habits: [Habit]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: title)
            VStack(spacing: 12) {
                ForEach(habits) { habit in
                    row(habit)
                }
            }
        }
    }

    /// A plain `.onTapGesture` on the whole card, not a `Button`, with the checkbox as a real
    /// sibling `Button` — nesting a `Button` inside another `Button`'s label (as an earlier
    /// version of this row did) makes tap routing unreliable. This is the same pattern
    /// `TimeGutterView`'s task rows already use for the same reason.
    private func row(_ habit: Habit) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: habit.icon)
                    .foregroundStyle(Color(hex: habit.colorHex))
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.name)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(.primary)
                    Text(habit.frequency.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                todayButton(habit)
            }
            MiniHabitStrip(habit: habit)
        }
        .card()
        .contentShape(Rectangle())
        .onTapGesture { selected = habit }
    }

    /// Checks today in place, on the main screen — the calendar grid (opened by tapping the
    /// rest of the row) is only needed to fill in a day that was missed.
    private func todayButton(_ habit: Habit) -> some View {
        let isChecked = isCheckedToday(habit)
        return Button {
            toggleToday(habit)
        } label: {
            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isChecked ? Color(hex: habit.colorHex) : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isChecked ? "Mark \(habit.name) not done today" : "Mark \(habit.name) done today")
    }

    private func isCheckedToday(_ habit: Habit) -> Bool {
        let today = calendar.startOfDay(for: Date())
        return habit.checkInsList.contains { calendar.isDate($0.date, inSameDayAs: today) }
    }

    private func toggleToday(_ habit: Habit) {
        let today = calendar.startOfDay(for: Date())
        if let existing = habit.checkInsList.first(where: { calendar.isDate($0.date, inSameDayAs: today) }) {
            context.delete(existing)
        } else {
            let checkIn = CheckIn(date: today)
            checkIn.habit = habit
            context.insert(checkIn)
        }
        try? context.save()
    }
}

/// A compact, non-interactive preview of the last ten weeks — enough to read a recent pattern
/// at a glance without embedding the full interactive grid (whose per-day buttons would conflict
/// with the row's own tap target) into a list row.
private struct MiniHabitStrip: View {
    let habit: Habit

    private let calendar = Calendar.current
    private let weeks = 10

    private var checkInsByDay: [Date: CheckIn] {
        Dictionary(uniqueKeysWithValues: habit.checkInsList.map { (calendar.startOfDay(for: $0.date), $0) })
    }

    private var maxValue: Double {
        checkInsByDay.values.map(\.value).max() ?? 0
    }

    private var days: [Date] {
        let today = calendar.startOfDay(for: Date())
        return (0..<(weeks * 7)).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(days, id: \.self) { day in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color(for: day))
                    .frame(height: 14)
            }
        }
    }

    private func color(for day: Date) -> Color {
        guard let checkIn = checkInsByDay[day] else { return Theme.canvas }
        if habit.unitType == .checkIn { return Color(hex: habit.colorHex) }
        guard maxValue > 0 else { return Theme.canvas }
        let level = min(1, max(0.2, checkIn.value / maxValue))
        return Color(hex: habit.colorHex).opacity(0.25 + 0.75 * level)
    }
}
