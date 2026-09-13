import SwiftUI
import SwiftData

/// Opened by tapping a grid cell. Simple check-in habits are a single tap to toggle; numeric
/// habits get a value field. Either way, a note is always optional and never required.
struct CheckInEntryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Bindable var habit: Habit
    let date: Date

    @State private var isChecked: Bool
    @State private var value: Double
    @State private var note: String
    private let existing: CheckIn?

    init(habit: Habit, date: Date) {
        self.habit = habit
        self.date = date
        let day = Calendar.current.startOfDay(for: date)
        let match = habit.checkInsList.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
        self.existing = match
        _isChecked = State(initialValue: match != nil)
        _value = State(initialValue: match?.value ?? 1)
        _note = State(initialValue: match?.note ?? "")
    }

    private var unitSuffix: String {
        switch habit.unitType {
        case .checkIn: ""
        case .time: "min"
        case .distance: "mi"
        case .calories: "cal"
        case .money: "$"
        case .custom: habit.customUnitLabel
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .center)

                if habit.unitType == .checkIn {
                    Button {
                        isChecked.toggle()
                    } label: {
                        Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 64))
                            .foregroundStyle(isChecked ? Color(hex: habit.colorHex) : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    HStack {
                        TextField("Value", value: $value, format: .number)
                            .keyboardType(.decimalPad)
                            .font(.title2)
                        if !unitSuffix.isEmpty {
                            Text(unitSuffix)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeading(text: "Note")
                    TextField("Optional", text: $note, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(2...6)
                        .padding(14)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Spacer()
            }
            .padding(Theme.gutter)
            .background(Theme.canvas)
            .navigationTitle(habit.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
                if existing != nil {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button("Remove check-in", role: .destructive, action: remove)
                    }
                }
            }
        }
    }

    private func save() {
        if habit.unitType == .checkIn, !isChecked {
            remove()
            return
        }

        if let existing {
            existing.value = habit.unitType == .checkIn ? 1 : value
            existing.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let checkIn = CheckIn(
                date: date,
                value: habit.unitType == .checkIn ? 1 : value,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            checkIn.habit = habit
            context.insert(checkIn)
        }
        try? context.save()
        dismiss()
    }

    private func remove() {
        if let existing {
            context.delete(existing)
            try? context.save()
        }
        dismiss()
    }
}
