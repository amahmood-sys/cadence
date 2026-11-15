import SwiftUI
import SwiftData

/// Describe a reminder in plain language and the AI turns it into a schedule — same
/// propose-then-approve shape as task capture: the model reads the request, every field it
/// returns is re-validated, and nothing is scheduled until the person taps Save.
struct ReminderComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var preferenceRecords: [Preferences]

    @State private var input = ""
    @State private var isThinking = false
    @State private var errorMessage: String?
    @State private var proposal: ReminderInterpreter.Proposal?
    @State private var showManualForm = false

    @State private var manualTitle = ""
    @State private var manualContentKind: ReminderContentKind = .quote
    @State private var manualMessage = ""
    @State private var manualRepeat: ReminderRepeat = .daily
    @State private var manualTime = Date()
    // Start == end left nothing to pick from, so the reminder saved but never fired.
    @State private var manualWindowStart = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var manualWindowEnd = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: Date()) ?? Date()

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }
    private var aiAvailable: Bool {
        preferences.aiEnabled && OnDeviceModel.isAvailable
    }

    var body: some View {
        NavigationStack {
            Form {
            Group {
                if let proposal {
                    proposalSection(proposal)
                } else if showManualForm {
                    manualSection
                } else {
                    describeSection
                }
                        }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
            .navigationTitle("New Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    // MARK: - Describe (AI)

    private var describeSection: some View {
        Group {
            Section {
                TextField(
                    "e.g. \"remind me randomly during the day with a quote\" or \"nudge me at 7am on weekdays to get after it\"",
                    text: $input,
                    axis: .vertical
                )
                .lineLimit(3...6)
            } header: {
                Text("Describe the reminder")
            } footer: {
                if !aiAvailable {
                    Text("This needs Apple's on-device model, which isn't available on this device — set this up manually below instead.")
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    Task { await createWithAI() }
                } label: {
                    if isThinking {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Reading that")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Text("Create with AI")
                            .frame(maxWidth: .infinity)
                    }
                }
                .disabled(!aiAvailable || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking)

                Button("Set it up manually") {
                    showManualForm = true
                }
            }
        }
    }

    private func createWithAI() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isThinking = true
        errorMessage = nil
        defer { isThinking = false }

        do {
            proposal = try await ReminderInterpreter().interpret(text)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Proposal (AI result, still editable-free — approve or discard)

    @ViewBuilder
    private func proposalSection(_ proposal: ReminderInterpreter.Proposal) -> some View {
        Section("Before I schedule this") {
            LabeledContent("Title", value: proposal.title)
            LabeledContent("Sends", value: proposal.contentKind.label)
            if proposal.contentKind == .custom {
                Text(proposal.message)
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Repeats", value: proposal.repeatPattern.label)
            if proposal.repeatPattern == .random {
                LabeledContent("Between", value: windowLabel(start: proposal.windowStartMinutes, end: proposal.windowEndMinutes))
            } else {
                LabeledContent("At", value: timeLabel(hour: proposal.hour, minute: proposal.minute))
            }
        }

        Section {
            Button("Save") { save(proposal) }
            Button("Start over", role: .destructive) {
                self.proposal = nil
                input = ""
            }
        }
    }

    private func save(_ proposal: ReminderInterpreter.Proposal) {
        let rule = ReminderRule(
            title: proposal.title,
            contentKind: proposal.contentKind,
            message: proposal.message,
            repeatPattern: proposal.repeatPattern,
            hour: proposal.hour,
            minute: proposal.minute,
            windowStartMinutes: proposal.windowStartMinutes,
            windowEndMinutes: proposal.windowEndMinutes,
            createdByAI: true
        )
        context.insert(rule)
        try? context.save()
        NotificationService.scheduleReminderRule(rule)
        Task { await NotificationService.requestAuthorization() }
        dismiss()
    }

    // MARK: - Manual form

    private var manualSection: some View {
        Group {
            Section("Label") {
                TextField("e.g. Evening motivation", text: $manualTitle)
            }

            Section("Sends") {
                Picker("Content", selection: $manualContentKind) {
                    ForEach(ReminderContentKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if manualContentKind == .custom {
                    TextField("What should it say?", text: $manualMessage, axis: .vertical)
                        .lineLimit(2...4)
                }
            }

            Section("Repeats") {
                Picker("Repeat", selection: $manualRepeat) {
                    ForEach(ReminderRepeat.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)

                if manualRepeat == .random {
                    DatePicker("From", selection: $manualWindowStart, displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: $manualWindowEnd, displayedComponents: .hourAndMinute)
                } else {
                    DatePicker("At", selection: $manualTime, displayedComponents: .hourAndMinute)
                }
            }

            Section {
                Button("Save") { saveManual() }
                    .disabled(manualTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (manualContentKind == .custom && manualMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        || (manualRepeat == .random && minutesFrom(manualWindowEnd) <= minutesFrom(manualWindowStart)))
            }
        }
    }

    private func saveManual() {
        let rule = ReminderRule(
            title: manualTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            contentKind: manualContentKind,
            message: manualMessage.trimmingCharacters(in: .whitespacesAndNewlines),
            repeatPattern: manualRepeat,
            hour: minutesFrom(manualTime) / 60,
            minute: minutesFrom(manualTime) % 60,
            windowStartMinutes: minutesFrom(manualWindowStart),
            windowEndMinutes: minutesFrom(manualWindowEnd),
            createdByAI: false
        )
        context.insert(rule)
        try? context.save()
        NotificationService.scheduleReminderRule(rule)
        Task { await NotificationService.requestAuthorization() }
        dismiss()
    }

    // MARK: - Formatting

    private func minutesFrom(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func timeLabel(hour: Int, minute: Int) -> String {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let date = Calendar.current.date(from: components) ?? Date()
        return Format.clock(date)
    }

    private func windowLabel(start: Int, end: Int) -> String {
        "\(timeLabel(hour: start / 60, minute: start % 60)) – \(timeLabel(hour: end / 60, minute: end % 60))"
    }
}
