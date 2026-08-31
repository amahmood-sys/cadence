import SwiftUI
import SwiftData

/// Creates a new habit, or edits an existing one when `habit` is non-nil.
struct HabitComposerView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let habit: Habit?

    @State private var name: String
    @State private var icon: String
    @State private var color: Color
    @State private var unitType: HabitUnitType
    @State private var customUnitLabel: String
    @State private var frequency: HabitFrequency
    @State private var targetCount: Int
    @State private var customWeekdays: Set<Int>

    private static let iconChoices = [
        "checkmark.circle", "flame", "drop", "bolt", "heart", "book",
        "figure.run", "moon.zzz", "cup.and.saucer", "dumbbell", "leaf",
        "pencil", "brain.head.profile", "bed.double", "sun.max", "guitars",
    ]

    private static let weekdaySymbols = Calendar.current.veryShortStandaloneWeekdaySymbols

    init(habit: Habit?) {
        self.habit = habit
        _name = State(initialValue: habit?.name ?? "")
        _icon = State(initialValue: habit?.icon ?? "checkmark.circle")
        _color = State(initialValue: Color(hex: habit?.colorHex ?? "4B5D73"))
        _unitType = State(initialValue: habit?.unitType ?? .checkIn)
        _customUnitLabel = State(initialValue: habit?.customUnitLabel ?? "")
        _frequency = State(initialValue: habit?.frequency ?? .daily)
        _targetCount = State(initialValue: habit?.targetCount ?? 1)
        _customWeekdays = State(initialValue: Set(habit?.customWeekdays ?? []))
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    nameField
                    iconAndColor
                    unitSection
                    frequencySection
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(habit == nil ? "New Habit" : "Edit Habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeading(text: "Name")
            TextField("e.g. Drink water", text: $name)
                .textFieldStyle(.plain)
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var iconAndColor: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "Icon & Color")
            VStack(alignment: .leading, spacing: 14) {
                FlowLayout(spacing: 8) {
                    ForEach(Self.iconChoices, id: \.self) { candidate in
                        Button {
                            icon = candidate
                        } label: {
                            Image(systemName: candidate)
                                .font(.subheadline)
                                .frame(width: 36, height: 36)
                                .background(
                                    icon == candidate ? color : Theme.canvas,
                                    in: Circle()
                                )
                                .foregroundStyle(icon == candidate ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                ColorPicker("Color", selection: $color, supportsOpacity: false)
            }
            .card()
        }
    }

    private var unitSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "What you're tracking")
            VStack(alignment: .leading, spacing: 14) {
                FlowLayout(spacing: 8) {
                    ForEach(HabitUnitType.allCases, id: \.self) { type in
                        chip(type.label, isSelected: unitType == type) { unitType = type }
                    }
                }
                if unitType == .custom {
                    TextField("Unit label, e.g. \"pages\"", text: $customUnitLabel)
                        .textFieldStyle(.plain)
                }
            }
            .card()
        }
    }

    private var frequencySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "Frequency")
            VStack(alignment: .leading, spacing: 14) {
                FlowLayout(spacing: 8) {
                    ForEach(HabitFrequency.allCases, id: \.self) { freq in
                        chip(freq.label, isSelected: frequency == freq) { frequency = freq }
                    }
                }

                if frequency == .weekly {
                    Stepper("\(targetCount)x per week", value: $targetCount, in: 1...7)
                }

                if frequency == .custom {
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { weekday in
                            weekdayToggle(weekday)
                        }
                    }
                }
            }
            .card()
        }
    }

    private func weekdayToggle(_ weekday: Int) -> some View {
        let isOn = customWeekdays.contains(weekday)
        return Button {
            if isOn { customWeekdays.remove(weekday) } else { customWeekdays.insert(weekday) }
        } label: {
            Text(Self.weekdaySymbols[weekday - 1])
                .font(.caption.weight(.medium))
                .frame(width: 32, height: 32)
                .background(isOn ? color : Theme.canvas, in: Circle())
                .foregroundStyle(isOn ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func chip(_ text: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isSelected ? color : Theme.canvas, in: Capsule())
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUnitLabel = customUnitLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let hex = color.toHex()

        if let habit {
            habit.name = trimmedName
            habit.icon = icon
            habit.colorHex = hex
            habit.unitType = unitType
            habit.customUnitLabel = trimmedUnitLabel
            habit.frequency = frequency
            habit.targetCount = targetCount
            habit.customWeekdays = Array(customWeekdays)
        } else {
            let habit = Habit(
                name: trimmedName,
                icon: icon,
                colorHex: hex,
                unitType: unitType,
                customUnitLabel: trimmedUnitLabel,
                frequency: frequency,
                targetCount: targetCount,
                customWeekdays: Array(customWeekdays)
            )
            context.insert(habit)
        }

        try? context.save()
        dismiss()
    }
}
