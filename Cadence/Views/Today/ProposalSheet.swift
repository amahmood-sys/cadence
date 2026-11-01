import SwiftUI
import SwiftData

/// Shows exactly what was understood before anything is written. Nothing here is committed
/// until Approve is tapped.
///
/// Every value the AI guessed is directly tappable — duration, priority and category open a
/// menu in place. There is deliberately no edit mode: hiding three one-tap corrections behind
/// a button made the AI's guesses feel more fixed than they are.
struct ProposalSheet: View {
    @Binding var proposal: Proposal
    var onApprove: () -> Void
    var onReject: () -> Void
    /// Nil means the user chose not to give it a duration.
    var onDurationChange: (Int?) -> Void

    private let durationOptions = [10, 15, 20, 30, 45, 60, 90, 120, 180, 240]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Button("Discard", action: onReject)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(minHeight: 44)
                        Spacer()
                    }
                    .padding(.horizontal, 24)

                    VStack(alignment: .leading, spacing: 16) {
                        // Title field
                        TextField("Task", text: $proposal.title, axis: .vertical)
                            .font(.title.weight(.bold))
                            .textFieldStyle(.plain)

                        // Chips
                        FlowLayout(spacing: 8) {
                            durationChip
                            importanceChip
                            categoryChip
                        }

                        // Deadline and notes
                        if let deadline = proposal.parsed.deadline {
                            Label("Due \(Format.relativeDay(deadline))", systemImage: "calendar.badge.exclamationmark")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        if let note = proposal.estimateNote {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 24)

                    if let failure = proposal.aiFailure {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 24)
                    }

                    if let clarification = proposal.parsed.clarification {
                        clarificationNote(clarification)
                    }
                    if let recurrence = proposal.parsed.detectedRecurrence {
                        recurrenceNote(recurrence)
                    }

                    notesField
                    slots
                }
                .padding(.vertical, 16)
            }
            .background(Theme.sheet)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { approveBar }
        }
        .presentationDetents([.medium, .large])
    }


    // MARK: - Tappable values

    private var durationChip: some View {
        Menu {
            Button {
                onDurationChange(nil)
            } label: {
                if !proposal.hasDuration {
                    Label("No duration", systemImage: "checkmark")
                } else {
                    Text("No duration")
                }
            }
            Divider()
            ForEach(durationOptions, id: \.self) { minutes in
                Button {
                    onDurationChange(minutes)
                } label: {
                    if proposal.hasDuration, minutes == proposal.durationMinutes {
                        Label(Format.duration(minutes: minutes), systemImage: "checkmark")
                    } else {
                        Text(Format.duration(minutes: minutes))
                    }
                }
            }
        } label: {
            chipLabel(
                proposal.hasDuration ? Format.duration(minutes: proposal.durationMinutes) : "No duration",
                system: "clock"
            )
        }
    }

    private var importanceChip: some View {
        Menu {
            ForEach(Importance.allCases.reversed(), id: \.self) { level in
                Button {
                    proposal.importance = level
                    // Importance feeds the slot scoring, so re-rank the times here instead of
                    // leaving suggestions that were ranked for the old priority.
                    onDurationChange(proposal.durationMinutes)
                } label: {
                    if level == proposal.importance {
                        Label(level.label, systemImage: "checkmark")
                    } else {
                        Text(level.label)
                    }
                }
            }
        } label: {
            chipLabel(proposal.importance.label, system: "flag")
        }
    }

    private var categoryChip: some View {
        Menu {
            ForEach(TaskCategory.allCases, id: \.self) { category in
                Button {
                    proposal.category = category
                } label: {
                    if category == proposal.category {
                        Label(category.label, systemImage: "checkmark")
                    } else {
                        Label(category.label, systemImage: category.symbol)
                    }
                }
            }
        } label: {
            chipLabel(proposal.category.label, system: proposal.category.symbol)
        }
    }

    /// Carries a chevron so it reads as something you can change, not a static badge.
    private func chipLabel(_ text: String, system: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: system)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(.footnote)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(Color(.secondarySystemFill), in: Capsule())
        .foregroundStyle(.primary)
    }

    // MARK: - Notes

    private var notesField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField(
                "What does this involve?",
                text: $proposal.notes,
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.body)
            .lineLimit(2...6)
            .padding(.bottom, 10)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1)
            }
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Notes from the parser

    private func clarificationNote(_ clarification: ParsedTask.Clarification) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(clarification.question)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
            Text(clarification.reason)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }

    private func recurrenceNote(_ recurrence: String) -> some View {
        Label(
            "Sounds like this repeats \(recurrence). This one is a single task — set up a repeat in the task itself.",
            systemImage: "repeat"
        )
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }

    // MARK: - Times

    @ViewBuilder
    private var slots: some View {
        if !proposal.hasDuration {
            VStack(alignment: .leading, spacing: 12) {
                Text("No time")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 24)
                Text("Without a duration there is nothing to fit against your calendar. This will go on the list untimed — give it a duration if you want a time.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(proposal.candidates.isEmpty ? "No opening found" : "Suggested time")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 24)

                if proposal.candidates.isEmpty {
                    Text("Nothing free between your working hours. Pick your own time below, or add it without one.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                } else {
                    ForEach(proposal.candidates) { candidate in
                        slotRow(candidate)
                    }
                }

                customTimeRow
                noTimeRow
            }
        }
    }

    /// A slot is preselected by default, so without this there is no way to say "not now".
    private var noTimeRow: some View {
        Button {
            proposal.skipScheduling = true
            proposal.customStart = nil
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: proposal.skipScheduling ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(proposal.skipScheduling ? Theme.accent : .secondary)
                    .font(.system(size: 18, weight: .semibold))

                VStack(alignment: .leading, spacing: 4) {
                    Text("No time")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Just add it to the list")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24)
    }

    /// An escape hatch from the suggestions: any date, any time, however far ahead.
    private var customTimeRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                if proposal.customStart == nil {
                    proposal.customStart = defaultCustomStart
                    proposal.skipScheduling = false
                } else {
                    proposal.customStart = nil
                }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: proposal.customStart != nil ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(proposal.customStart != nil ? Theme.accent : .secondary)
                        .font(.system(size: 18, weight: .semibold))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pick a time")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Any date, including further ahead")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)

            if proposal.customStart != nil {
                DatePicker(
                    "Starts",
                    selection: Binding(
                        get: { proposal.customStart ?? defaultCustomStart },
                        set: { proposal.customStart = $0 }
                    ),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.compact)
                .padding(.horizontal, 24)

                if let start = proposal.customStart {
                    Text("Ends \(Format.clock(start.addingTimeInterval(TimeInterval(proposal.durationMinutes * 60))))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 24)
                }
            }
        }
    }

    /// Starts from the best suggestion if there is one, so the picker opens somewhere sensible
    /// instead of defaulting to this exact second.
    private var defaultCustomStart: Date {
        if let suggested = proposal.selectedCandidate?.start { return suggested }
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? Date()
    }

    private func slotRow(_ candidate: ScheduleCandidate) -> some View {
        let isSelected = proposal.customStart == nil
            && !proposal.skipScheduling
            && proposal.selectedCandidate?.id == candidate.id

        return Button {
            proposal.selectedCandidateID = candidate.id
            proposal.customStart = nil
            proposal.skipScheduling = false
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Theme.accent : .secondary)
                    .font(.system(size: 18, weight: .semibold))

                VStack(alignment: .leading, spacing: 4) {
                    Text(candidate.range)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(Format.relativeDay(candidate.start))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ForEach(candidate.reasons, id: \.self) { reason in
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24)
    }

    private var approveBar: some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(Color.primary.opacity(0.08))
            Button(action: onApprove) {
                Text(proposal.hasSlot ? "Approve" : "Add without a time")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Theme.accent, in: Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 44)
        }
        .background(Theme.sheet)
    }
}
