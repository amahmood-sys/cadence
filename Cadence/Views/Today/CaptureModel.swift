import Foundation
import SwiftData

struct Proposal {
    var parsed: ParsedTask
    var candidates: [ScheduleCandidate]
    var selectedCandidateID: UUID?

    var title: String
    var durationMinutes: Int
    /// False when the user chose not to give it one. Without a length there is nothing to fit
    /// against the calendar, so this also means no times get suggested.
    var hasDuration = true
    /// Set when the user explicitly declines a time. A slot is always preselected otherwise,
    /// so without this there was no way to add something with a duration but no time.
    var skipScheduling = false
    var importance: Importance
    var category: TaskCategory
    var goal: Goal?
    var notes: String = ""
    /// Set when the user picks their own date and time, overriding the suggested slots.
    var customStart: Date?
    var estimateNote: String?
    var aiFailure: String?
    var userChangedDuration = false

    var selectedCandidate: ScheduleCandidate? {
        candidates.first { $0.id == selectedCandidateID } ?? candidates.first
    }

    /// What will actually be scheduled: a hand-picked time wins over any suggestion.
    var chosenStart: Date? {
        guard hasDuration, !skipScheduling else { return nil }
        return customStart ?? selectedCandidate?.start
    }

    var chosenEnd: Date? {
        guard let start = chosenStart else { return nil }
        if customStart != nil {
            return start.addingTimeInterval(TimeInterval(durationMinutes * 60))
        }
        return selectedCandidate?.end
    }

    var hasSlot: Bool { chosenStart != nil }
}

@Observable
final class CaptureModel {
    var input = ""
    var isThinking = false
    var proposal: Proposal?
    var errorMessage: String?

    private var lastInputs: SchedulingInputs?
    private var lastBusy: [BusyInterval] = []
    private var lastEngine: SchedulingEngine?

    var canSubmit: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    func submit(context: ModelContext, calendarEvents: [BusyInterval], preferences: Preferences) async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        isThinking = true
        errorMessage = nil
        defer { isThinking = false }

        let history = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        let profile = ProductivityProfile.build(from: history)

        let key = preferences.aiEnabled ? APIKeyStore.load() : ""
        // The AI toggle being on with no key stored used to fail silently, which just looked
        // like the AI doing nothing. Say so instead.
        let missingKey = preferences.aiEnabled && key.isEmpty
            ? "No API key saved on this device. Add one in Settings to turn on the AI layer."
            : nil

        let interpreter = TaskInterpreter(
            client: key.isEmpty ? nil : AIClient(apiKey: key),
            aiEnabled: preferences.aiEnabled,
            workdayStartMinutes: preferences.workdayStartMinutes,
            workdayEndMinutes: preferences.workdayEndMinutes
        )
        let outcome = await interpreter.interpret(text)
        let parsed = outcome.parsed

        let personalized = parsed.durationWasExplicit
            ? (minutes: parsed.durationMinutes, isPersonalized: false)
            : profile.estimate(baseMinutes: parsed.durationMinutes, category: parsed.category)

        let busy = calendarEvents + Self.scheduledBlocks(from: history)
        let engine = SchedulingEngine(
            workdayStartMinutes: preferences.workdayStartMinutes,
            workdayEndMinutes: preferences.workdayEndMinutes,
            minimumBreakMinutes: preferences.minimumBreakMinutes,
            productivity: profile
        )

        let inputs = SchedulingInputs(
            durationMinutes: personalized.minutes,
            preferredDay: parsed.scheduledDay,
            explicitTime: parsed.explicitTime,
            partOfDay: parsed.partOfDay,
            deadline: parsed.deadline,
            importance: parsed.importance
        )

        let candidates = engine.candidates(for: inputs, busy: busy)

        lastInputs = inputs
        lastBusy = busy
        lastEngine = engine

        proposal = Proposal(
            parsed: parsed,
            candidates: candidates,
            selectedCandidateID: candidates.first?.id,
            title: parsed.title,
            durationMinutes: personalized.minutes,
            importance: parsed.importance,
            category: parsed.category,
            estimateNote: personalized.isPersonalized
                ? profile.biasDescription(for: parsed.category)
                : nil,
            aiFailure: outcome.aiFailure ?? missingKey
        )
    }

    /// Re-runs the scheduler after the user edits the duration. Never applied silently —
    /// the new times land back in the same proposal awaiting approval.
    func rescheduleForEditedDuration(_ minutes: Int?) {
        guard var current = proposal, var inputs = lastInputs, let engine = lastEngine else { return }

        // No duration means nothing to fit, so the suggestions get dropped instead of leaving
        // times on screen that were ranked for a length the task no longer claims.
        guard let minutes else {
            current.hasDuration = false
            current.candidates = []
            current.selectedCandidateID = nil
            current.customStart = nil
            current.userChangedDuration = true
            current.estimateNote = nil
            proposal = current
            return
        }

        inputs.durationMinutes = minutes
        inputs.importance = current.importance

        let candidates = engine.candidates(for: inputs, busy: lastBusy)
        current.durationMinutes = minutes
        current.hasDuration = true
        current.candidates = candidates
        current.selectedCandidateID = candidates.first?.id
        current.userChangedDuration = true
        current.estimateNote = nil

        lastInputs = inputs
        proposal = current
    }

    @discardableResult
    func approve(
        context: ModelContext,
        notificationsEnabled: Bool,
        calendarService: CalendarService? = nil,
        calendarSyncEnabled: Bool = false
    ) -> TaskItem? {
        guard let proposal else { return nil }

        let task = TaskItem(
            title: proposal.title,
            details: proposal.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            estimatedMinutes: proposal.durationMinutes,
            importance: proposal.importance,
            category: proposal.category,
            dueDate: proposal.parsed.deadline,
            rawInput: input,
            aiGenerated: proposal.parsed.source == .ai,
            aiConfidence: proposal.parsed.confidence
        )
        task.source = .naturalLanguage
        task.userAdjustedEstimate = proposal.userChangedDuration
        task.estimate = proposal.hasDuration ? proposal.durationMinutes : nil
        task.goal = proposal.goal

        if let start = proposal.chosenStart, let end = proposal.chosenEnd {
            task.schedule(start: start, end: end)
            if calendarSyncEnabled {
                task.calendarEventID = calendarService?.syncEvent(for: task)
            }
        }

        context.insert(task)
        // Approving is an explicit commitment; don't leave it waiting on an autosave that a
        // termination could beat.
        try? context.save()

        if notificationsEnabled {
            NotificationService.scheduleTaskReminder(for: task)
        }

        WidgetBridge.refresh(context: context)

        reset()
        return task
    }

    func reset() {
        input = ""
        proposal = nil
        errorMessage = nil
        lastInputs = nil
        lastBusy = []
        lastEngine = nil
    }

    private static func scheduledBlocks(from tasks: [TaskItem]) -> [BusyInterval] {
        tasks.compactMap { task in
            guard task.status.isOpen, let start = task.scheduledStart, let end = task.scheduledEnd else { return nil }
            return BusyInterval(start: start, end: end, title: task.title, isCalendarEvent: false)
        }
    }
}
