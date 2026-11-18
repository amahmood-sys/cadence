import Foundation
import SwiftData

/// A repeat picked on the approval sheet, before there is a task to hold it.
struct RepeatChoice: Equatable {
    var rule: TaskRepeat = .never
    var interval = 1
    var unit: RepeatUnit = .week
    /// Calendar numbering, 1 = Sunday.
    var weekdays: Set<Int> = []
    var customLabel = ""

    /// Recognised phrases keep their own wording ("Every Monday"); once edited, the label
    /// describes the settings instead.
    var label: String {
        guard rule == .custom else { return rule.label }
        if !customLabel.isEmpty { return customLabel }
        let base = "Every \(interval == 1 ? "" : "\(interval) ")\(unit.label(count: interval))"
        guard unit == .week, !weekdays.isEmpty else { return base }
        let symbols = Calendar.current.shortWeekdaySymbols
        return base + " on " + weekdays.sorted().map { symbols[$0 - 1] }.joined(separator: ", ")
    }

    /// Reads the recurrence phrase from the parse ("every monday", "daily"). Unknown wording
    /// returns nil rather than a guess, and the sheet says what it heard instead.
    init?(phrase: String) {
        let p = phrase.lowercased().trimmingCharacters(in: .whitespaces)
        let days = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        switch p {
        case "daily", "every day": rule = .daily
        case "weekdays", "every weekday": rule = .weekdays
        case "weekly", "every week": rule = .weekly
        case "monthly", "every month": rule = .monthly
        case "every other day":
            rule = .custom; unit = .day; interval = 2; customLabel = "Every other day"
        case "every weekend":
            rule = .custom; weekdays = [1, 7]; customLabel = "Weekends"
        default:
            guard p.hasPrefix("every "), let i = days.firstIndex(of: String(p.dropFirst(6))) else { return nil }
            rule = .custom; weekdays = [i + 1]; customLabel = "Every \(days[i].capitalized)"
        }
    }

    init(rule: TaskRepeat = .never) { self.rule = rule }
}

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
    var notes: String = ""
    /// Set when the user picks their own date and time, overriding the suggested slots.
    var customStart: Date?
    var estimateNote: String?
    var aiFailure: String?
    var userChangedDuration = false
    var repeatChoice = RepeatChoice()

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
    /// Set when the text arrived from Siri or Shortcuts, so the sheet goes straight to the
    /// proposal instead of waiting for a second "Add" on words already given.
    var submitOnAppear = false

    private var lastInputs: SchedulingInputs?
    private var lastBusy: [BusyInterval] = []
    private var lastEngine: SchedulingEngine?

    var canSubmit: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    /// Bumped by `reset()`, so a proposal still being worked out when the sheet is cancelled
    /// can't land afterwards and reopen as a stale sheet on the next "+".
    private var submitGeneration = 0

    func submit(context: ModelContext, calendarEvents: [BusyInterval], preferences: Preferences) async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let generation = submitGeneration

        isThinking = true
        errorMessage = nil
        defer { isThinking = false }

        let history = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        let profile = ProductivityProfile.build(from: history)

        let interpreter = TaskInterpreter(
            aiEnabled: preferences.aiEnabled,
            workdayStartMinutes: preferences.workdayStartMinutes,
            workdayEndMinutes: preferences.workdayEndMinutes
        )
        let outcome = await interpreter.interpret(text)
        guard generation == submitGeneration else { return }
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
            aiFailure: outcome.aiFailure,
            repeatChoice: parsed.detectedRecurrence.flatMap(RepeatChoice.init(phrase:)) ?? RepeatChoice()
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
        inputs.deadline = current.parsed.deadline

        let candidates = engine.candidates(for: inputs, busy: lastBusy)
        // A priority or due-date change re-ranks too: keep the time the user picked if it
        // still fits, and only count it as an edited estimate when the length really changed.
        let pickedStart = current.selectedCandidate?.start
        current.userChangedDuration = current.userChangedDuration || !current.hasDuration || minutes != current.durationMinutes
        current.durationMinutes = minutes
        current.hasDuration = true
        current.candidates = candidates
        current.selectedCandidateID = candidates.first { $0.start == pickedStart }?.id ?? candidates.first?.id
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

        if let start = proposal.chosenStart, let end = proposal.chosenEnd {
            task.schedule(start: start, end: end)
            // Repeats hang off the start time, so an untimed task never gets one.
            let choice = proposal.repeatChoice
            task.repeatRule = choice.rule
            task.repeatInterval = choice.interval
            task.repeatUnit = choice.unit
            task.repeatWeekdays = choice.weekdays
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
        submitGeneration += 1
        input = ""
        proposal = nil
        errorMessage = nil
        lastInputs = nil
        lastBusy = []
        lastEngine = nil
    }

    static func scheduledBlocks(from tasks: [TaskItem]) -> [BusyInterval] {
        tasks.compactMap { task in
            guard task.status.isOpen, let start = task.scheduledStart, let end = task.scheduledEnd else { return nil }
            return BusyInterval(start: start, end: end, title: task.title, isCalendarEvent: false)
        }
    }
}
