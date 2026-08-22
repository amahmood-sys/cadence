import SwiftUI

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
                VStack(alignment: .leading, spacing: 24) {
                    understanding
                    if let failure = proposal.aiFailure {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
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
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Before I add this")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive, action: onReject)
                }
            }
            .safeAreaInset(edge: .bottom) { approveBar }
        }
        .presentationDetents([.medium, .large])
    }

    private var understanding: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Task", text: $proposal.title, axis: .vertical)
                .font(.title2)
                .fontWeight(.semibold)
                .textFieldStyle(.plain)

            // Wrapping, because three menus of varying width overflow a narrow phone.
            FlowLayout(spacing: 8) {
                durationChip
                importanceChip
                categoryChip
            }

            if let deadline = proposal.parsed.deadline {
                Label("Due \(Format.relativeDay(deadline))", systemImage: "calendar.badge.exclamationmark")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let note = proposal.estimateNote {
                Label(note, systemImage: "chart.line.uptrend.xyaxis")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Label(
                proposal.parsed.source == .ai ? "Interpreted by AI" : "Interpreted on device",
                systemImage: proposal.parsed.source == .ai ? "sparkles" : "iphone"
            )
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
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
        HStack(spacing: 5) {
            Image(systemName: system).font(.caption)
            Text(text).font(.subheadline)
            Image(systemName: "chevron.down")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.canvas, in: Capsule())
        .foregroundStyle(.primary)
    }

    // MARK: - Notes

    private var notesField: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeading(text: "Notes")
            TextField(
                "What does this involve?",
                text: $proposal.notes,
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .lineLimit(2...6)
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: - Notes from the parser

    private func clarificationNote(_ clarification: ParsedTask.Clarification) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(clarification.question)
                .font(.subheadline)
                .fontWeight(.medium)
            Text(clarification.reason)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func recurrenceNote(_ recurrence: String) -> some View {
        Label(
            "Sounds like this repeats \(recurrence). This one is a single task — set up a repeat in the task itself.",
            systemImage: "repeat"
        )
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: - Times

    @ViewBuilder
    private var slots: some View {
        if !proposal.hasDuration {
            // Nothing to fit against the calendar without a length, so no times are offered.
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(text: "No time")
                Text("Without a duration there is nothing to fit against your calendar. This will go on the list untimed — give it a duration if you want a time.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(text: proposal.candidates.isEmpty ? "No opening found" : "Suggested time")

                if proposal.candidates.isEmpty {
                    Text("Nothing free between your working hours. Pick your own time below, or add it without one.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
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
                    .font(.title3)

                VStack(alignment: .leading, spacing: 4) {
                    Text("No time")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Just add it to the list")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            .card()
        }
        .buttonStyle(.plain)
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
                        .font(.title3)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pick a time")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("Any date, including further ahead")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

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

                if let start = proposal.customStart {
                    Text("Ends \(Format.clock(start.addingTimeInterval(TimeInterval(proposal.durationMinutes * 60))))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .card()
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
            // Choosing a suggestion drops any hand-picked time, so only one is ever active.
            proposal.customStart = nil
            proposal.skipScheduling = false
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Theme.accent : .secondary)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 4) {
                    Text(candidate.range)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(Format.relativeDay(candidate.start))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ForEach(candidate.reasons, id: \.self) { reason in
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private var approveBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button(action: onApprove) {
                Text(proposal.hasSlot ? "Approve" : "Add without a time")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding(Theme.gutter)
        }
        .background(.bar)
    }
}
