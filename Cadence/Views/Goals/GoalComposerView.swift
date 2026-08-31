import SwiftUI
import SwiftData

/// Creates a new goal, or edits an existing one when `goal` is non-nil. Category is a closed
/// set of three presets — no custom entry.
///
/// Built as a plain scroll view rather than a `Form` — a `Form`'s `Section` imposes list-row
/// sizing on whatever's inside it, and the category chips (a custom `FlowLayout` of `Button`s,
/// the same kind `TaskDetailView` already uses correctly outside of a `Form`) rendered as
/// uneven, stretched rows once nested inside one.
struct GoalComposerView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let goal: Goal?

    @State private var title: String
    @State private var details: String
    @State private var category: GoalCategory
    @State private var hasTargetDate: Bool
    @State private var targetDate: Date

    init(goal: Goal?) {
        self.goal = goal
        _title = State(initialValue: goal?.title ?? "")
        _details = State(initialValue: goal?.details ?? "")
        _category = State(initialValue: goal?.category ?? .personal)
        _hasTargetDate = State(initialValue: goal?.targetDate != nil)
        _targetDate = State(initialValue: goal?.targetDate ?? Date())
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeading(text: "Title")
                        TextField("e.g. Learn SwiftUI", text: $title)
                            .textFieldStyle(.plain)
                            .padding(14)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeading(text: "Details")
                        TextField("What does reaching this look like?", text: $details, axis: .vertical)
                            .textFieldStyle(.plain)
                            .lineLimit(3...8)
                            .padding(14)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeading(text: "Category")
                        FlowLayout(spacing: 8) {
                            ForEach(GoalCategory.allCases, id: \.self) { preset in
                                categoryChip(preset)
                            }
                        }
                        .card()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeading(text: "Target date")
                        VStack(alignment: .leading, spacing: 14) {
                            Toggle("Set a target date", isOn: $hasTargetDate)
                            if hasTargetDate {
                                DatePicker("Target date", selection: $targetDate, displayedComponents: .date)
                                    .datePickerStyle(.compact)
                            }
                        }
                        .card()
                    }
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(goal == nil ? "New Goal" : "Edit Goal")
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

    private func categoryChip(_ preset: GoalCategory) -> some View {
        let isSelected = category == preset
        return Button {
            category = preset
        } label: {
            Label(preset.label, systemImage: preset.symbol)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isSelected ? Theme.accent : Theme.canvas, in: Capsule())
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)

        if let goal {
            goal.title = trimmedTitle
            goal.details = trimmedDetails
            goal.category = category
            goal.targetDate = hasTargetDate ? targetDate : nil
        } else {
            let goal = Goal(
                title: trimmedTitle,
                details: trimmedDetails,
                targetDate: hasTargetDate ? targetDate : nil,
                category: category
            )
            context.insert(goal)
        }

        try? context.save()
        dismiss()
    }
}
