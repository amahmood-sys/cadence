import SwiftUI

/// "Every N days/weeks/months", plus the weekday chips for weeks. Shared by the task detail
/// screen and the approval sheet so both offer the same custom repeat.
struct CustomRepeatEditor: View {
    @Binding var interval: Int
    @Binding var unit: RepeatUnit
    /// Calendar numbering, 1 = Sunday.
    @Binding var weekdays: Set<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The sentence is the only part allowed to give way; the stepper and the unit menu
            // keep their natural widths so "Months" can never clip.
            HStack(spacing: 8) {
                Text("Every \(interval == 1 ? "" : "\(interval) ")\(unit.label(count: interval))")
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Stepper("Interval", value: $interval, in: 1...30)
                    .labelsHidden()
                    .fixedSize()
                Menu {
                    ForEach(RepeatUnit.allCases, id: \.self) { option in
                        Button {
                            unit = option
                        } label: {
                            if option == unit {
                                Label(option.label(count: 2).capitalized, systemImage: "checkmark")
                            } else {
                                Text(option.label(count: 2).capitalized)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(unit.label(count: 2).capitalized)
                        Image(systemName: "chevron.up.chevron.down").font(.caption)
                    }
                    .font(.subheadline)
                    .frame(minHeight: 32)
                }
                .fixedSize()
                // Menu keeps its label's old width after a change, so "Weeks" → "Months" clipped
                // the M. A fresh identity per unit makes it measure again.
                .id(unit)
            }

            if unit == .week {
                weekdayChips
            }
        }
    }

    private var weekdayChips: some View {
        let calendar = Calendar.current
        let symbols = calendar.veryShortWeekdaySymbols
        // Calendar weekdays are 1 = Sunday; rotate so the row starts on the locale's first day.
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        return HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let on = weekdays.contains(day)
                Button {
                    var days = weekdays
                    if on { days.remove(day) } else { days.insert(day) }
                    // Keep at least one day; an empty set would quietly mean "the start's weekday".
                    guard !days.isEmpty else { return }
                    weekdays = days
                } label: {
                    Text(symbols[day - 1])
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(on ? Theme.onAccent : .primary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(on ? Theme.accent : Theme.sheetControl, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.weekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
