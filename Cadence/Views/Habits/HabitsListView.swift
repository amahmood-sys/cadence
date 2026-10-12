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
                VStack(alignment: .leading, spacing: 0) {
                    Text("Habits")
                        .font(.title)
                        .fontWeight(.bold)
                        .padding(.horizontal, 4)

                    if habits.isEmpty {
                        Text("No habits yet.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 120)
                    } else {
                        VStack(spacing: 16) {
                            ForEach(active) { habit in row(habit) }
                        }
                        .padding(.top, 24)

                        if !archived.isEmpty {
                            Text("Archived")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .padding(.top, 28)
                            VStack(spacing: 16) {
                                ForEach(archived) { habit in row(habit) }
                            }
                            .padding(.top, 8)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }
            // Clears the floating + and tab bar, matching RootView's own overlay clearance.
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 130) }
            .background(Theme.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showComposer) {
                HabitComposerView(habit: nil)
            }
            .sheet(item: $selected) { habit in
                HabitDetailView(habit: habit)
            }
        }
    }

    /// A plain `.onTapGesture` on the whole card, not a `Button`, with the check circle as a
    /// real sibling `Button` — nesting a `Button` inside another `Button`'s label makes tap
    /// routing unreliable. This is the same pattern the Day list's task rows use.
    private func row(_ habit: Habit) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text(String(habit.name.prefix(1)).uppercased())
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 36, height: 36)
                    .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(habit.frequency.label) · \(loggedDays(habit)) of the last 30 days")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                todayButton(habit)
            }
            MiniHabitStrip(habit: habit)
        }
        .padding(20)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { selected = habit }
    }

    private func loggedDays(_ habit: Habit) -> Int {
        let today = calendar.startOfDay(for: Date())
        guard let from = calendar.date(byAdding: .day, value: -29, to: today) else { return 0 }
        return Set(habit.checkInsList.map { calendar.startOfDay(for: $0.date) }.filter { $0 >= from && $0 <= today }).count
    }

    /// Checks today in place, on the main screen — the calendar grid (opened by tapping the
    /// rest of the row) is only needed to fill in a day that was missed.
    private func todayButton(_ habit: Habit) -> some View {
        let isChecked = isCheckedToday(habit)
        return Button {
            toggleToday(habit)
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(isChecked ? Theme.accent : Color(.systemGray), lineWidth: 2)
                    .background(Circle().fill(isChecked ? Theme.accent : .clear))
                if isChecked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 36, height: 36)
            .frame(width: 44, height: 44)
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

/// A compact, non-interactive preview of the last 15 weeks: one column per calendar week, one
/// row per weekday. Not the interactive grid — its per-day buttons would fight the card's own
/// tap target.
private struct MiniHabitStrip: View {
    let habit: Habit

    private let calendar = Calendar.current
    private let weeks = 15
    private let cell: CGFloat = 14
    private let gap: CGFloat = 4

    private var checkInsByDay: [Date: CheckIn] {
        Dictionary(habit.checkInsList.map { (calendar.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var maxValue: Double {
        checkInsByDay.values.map(\.value).max() ?? 0
    }

    private var columns: [[Date?]] {
        let today = calendar.startOfDay(for: Date())
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start else { return [] }
        return (0..<weeks).reversed().map { back in
            let weekStart = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek) ?? thisWeek
            return (0..<7).map { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: weekStart)
                return day.flatMap { $0 <= today ? $0 : nil }
            }
        }
    }

    var body: some View {
        HStack(spacing: gap) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, week in
                VStack(spacing: gap) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(day.map(color(for:)) ?? .clear)
                            .frame(width: cell, height: cell)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func color(for day: Date) -> Color {
        let empty = Color(.secondarySystemFill)
        guard let checkIn = checkInsByDay[day] else { return empty }
        if habit.unitType == .checkIn { return Theme.accent }
        guard maxValue > 0 else { return empty }
        let level = min(1, max(0.2, checkIn.value / maxValue))
        return Theme.accent.opacity(0.25 + 0.75 * level)
    }
}
