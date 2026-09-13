import SwiftUI

enum HabitGridScope: Equatable {
    case month(Date)
    case year(Int)
}

/// GitHub-contribution-style grid for one habit. Month view lays out a familiar calendar block
/// (7 columns, Sunday first, day numbers visible); year view is the real contribution-graph
/// layout — one column per week, scrolling horizontally, no numbers, just color.
struct HabitGridView: View {
    let habit: Habit
    let checkIns: [Date: CheckIn]
    let scope: HabitGridScope
    var onTapDay: (Date) -> Void

    private let calendar = Calendar.current

    private var maxValue: Double {
        checkIns.values.map(\.value).max() ?? 0
    }

    var body: some View {
        switch scope {
        case .month(let month):
            monthGrid(month)
        case .year(let year):
            yearGrid(year)
        }
    }

    // MARK: - Month

    private func monthGrid(_ month: Date) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        let days = monthDates(for: month)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                ForEach(calendar.veryShortStandaloneWeekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, date in
                    if let date {
                        monthCell(date)
                    } else {
                        Color.clear.frame(height: 36)
                    }
                }
            }
        }
    }

    private func monthCell(_ date: Date) -> some View {
        let isFuture = date > calendar.startOfDay(for: Date())
        return Button {
            onTapDay(date)
        } label: {
            Text("\(calendar.component(.day, from: date))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(fillLevel(for: date) > 0 ? .white : .secondary)
                .frame(height: 36)
                .frame(maxWidth: .infinity)
                .background(cellColor(for: date), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .opacity(isFuture ? 0.35 : 1)
        .accessibilityLabel(dayAccessibilityLabel(date))
    }

    private func monthDates(for month: Date) -> [Date?] {
        guard
            let range = calendar.range(of: .day, in: .month, for: month),
            let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: month))
        else { return [] }

        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        var dates: [Date?] = Array(repeating: nil, count: firstWeekday - 1)
        for day in range {
            dates.append(calendar.date(byAdding: .day, value: day - 1, to: firstOfMonth))
        }
        while dates.count % 7 != 0 { dates.append(nil) }
        return dates
    }

    // MARK: - Year

    private func yearGrid(_ year: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 3) {
                ForEach(Array(yearWeeks(for: year).enumerated()), id: \.offset) { _, week in
                    VStack(spacing: 3) {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                            if let date {
                                yearCell(date)
                            } else {
                                Color.clear.frame(width: 13, height: 13)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func yearCell(_ date: Date) -> some View {
        let isFuture = date > calendar.startOfDay(for: Date())
        return Button {
            onTapDay(date)
        } label: {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(cellColor(for: date))
                .frame(width: 13, height: 13)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .opacity(isFuture ? 0.35 : 1)
        .accessibilityLabel(dayAccessibilityLabel(date))
    }

    /// Weeks spanning the given year, Sunday-first, aligned so every week is a full 7 days —
    /// the same shape GitHub's own contribution graph uses.
    private func yearWeeks(for year: Int) -> [[Date?]] {
        guard
            let jan1 = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
            let dec31 = calendar.date(from: DateComponents(year: year, month: 12, day: 31))
        else { return [] }

        let startWeekday = calendar.component(.weekday, from: jan1)
        guard let gridStart = calendar.date(byAdding: .day, value: -(startWeekday - 1), to: jan1) else { return [] }

        var weeks: [[Date?]] = []
        var cursor = gridStart
        while cursor <= dec31 {
            var week: [Date?] = []
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: cursor) else { continue }
                week.append((day >= jan1 && day <= dec31) ? day : nil)
            }
            weeks.append(week)
            cursor = calendar.date(byAdding: .day, value: 7, to: cursor) ?? dec31
        }
        return weeks
    }

    // MARK: - Color

    /// 0 when nothing was logged, 1 for a simple check-in, or the value scaled against the
    /// highest value seen for this habit in the visible range — same idea as GitHub scaling
    /// intensity against your own busiest day, not a fixed target.
    private func fillLevel(for date: Date) -> Double {
        guard let checkIn = checkIns[calendar.startOfDay(for: date)] else { return 0 }
        if habit.unitType == .checkIn { return 1 }
        guard maxValue > 0 else { return 0 }
        return min(1, max(0.2, checkIn.value / maxValue))
    }

    private func cellColor(for date: Date) -> Color {
        let level = fillLevel(for: date)
        // Not `Theme.surface` — this grid sits inside a `.card()`, whose background *is*
        // `Theme.surface`. An empty cell in that color was invisible against its own card.
        guard level > 0 else { return Theme.canvas }
        return Color(hex: habit.colorHex).opacity(0.25 + 0.75 * level)
    }

    /// VoiceOver otherwise announces these cells as an unlabeled "button" — no date, no
    /// check-in state.
    private func dayAccessibilityLabel(_ date: Date) -> String {
        let day = date.formatted(date: .abbreviated, time: .omitted)
        let logged = checkIns[calendar.startOfDay(for: date)] != nil
        return logged ? "\(day), logged" : "\(day), not logged"
    }
}
