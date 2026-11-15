import Foundation
import FoundationModels

/// Turns a natural-language capture into a validated `ParsedTask`.
///
/// Two tiers, tried in order: Apple's on-device model (free, private, no setup, works on
/// eligible hardware), then `LocalTaskParser` alone. Every tier's output goes through the same
/// `merge` validation before it's trusted — the AI never gets a shortcut around "code decides"
/// just because the model changed.
struct TaskInterpreter {
    var localParser = LocalTaskParser()
    /// The "Use the AI layer" switch in Settings. Defaults true so existing call sites keep
    /// their current behavior.
    var aiEnabled: Bool = true
    var calendar: Calendar = .current
    var workdayStartMinutes = 9 * 60
    var workdayEndMinutes = 21 * 60

    struct Outcome {
        var parsed: ParsedTask
        /// Non-nil when an AI tier was configured/available but could not answer; the parse
        /// still succeeded on device, so this is a note, not a failure.
        var aiFailure: String?
    }

    func interpret(_ input: String, now: Date = Date()) async -> Outcome {
        let local = localParser.parse(input, now: now)
        guard aiEnabled else { return Outcome(parsed: local) }

        guard case .available = OnDeviceModel.availability else {
            guard case .unavailable(let reason) = OnDeviceModel.availability else { return Outcome(parsed: local) }
            return Outcome(parsed: local, aiFailure: reason)
        }

        do {
            let response = try await OnDeviceModel.respond(
                instructions: Self.systemPrompt,
                prompt: Self.userPrompt(
                    input: input, now: now, calendar: calendar,
                    workdayStartMinutes: workdayStartMinutes, workdayEndMinutes: workdayEndMinutes
                ),
                as: OnDeviceResponse.self,
                // The user is staring at a spinner in place of the Add button — the local
                // parse is already done, so don't make them wait long for a refinement.
                timeout: .seconds(5)
            )
            return Outcome(parsed: merge(response, into: local, now: now))
        } catch {
            return Outcome(
                parsed: local,
                aiFailure: (error as? OnDeviceModel.ModelError)?.errorDescription ?? error.localizedDescription
            )
        }
    }

    // MARK: - Validation

    /// The AI tier returns this shape — validated the same way regardless, so "AI proposes,
    /// code decides" doesn't quietly depend on the model answering cleanly.
    private func merge(_ response: some TaskInterpretationFields, into local: ParsedTask, now: Date) -> ParsedTask {
        var result = local
        result.source = .ai

        // The title always comes from the deterministic local parse, never from the model —
        // a short or ambiguous input ("hi") gives a small on-device model nothing to latch
        // onto, and it has been observed echoing this very prompt's own title-extraction
        // example back as the answer instead of admitting it doesn't know. The AI's job here
        // is analysis (date, duration, category, ...), not naming the task.
        if let day = validDay(response.date, now: now) {
            result.scheduledDay = day
        }

        // Only when the user actually said "by", "due" or "before" — the model otherwise
        // invents a due date from any mentioned day, and the sheet then shows one nobody set.
        // Keeps the local time of day, so "by 5pm" stays 5pm rather than becoming end of day.
        if let localDeadline = local.deadline, let deadlineDay = validDay(response.deadline, now: now) {
            let time = calendar.dateComponents([.hour, .minute], from: localDeadline)
            result.deadline = calendar.date(bySettingHour: time.hour ?? 23, minute: time.minute ?? 59, second: 0, of: deadlineDay)
        }
        // "by 5pm" is when it must be done; the model tends to hand that back as a start time.
        let localHasDeadlineTime = local.deadline.map {
            calendar.component(.hour, from: $0) != 23 || calendar.component(.minute, from: $0) != 59
        } ?? false

        result.partOfDay = PartOfDay(rawValue: response.partOfDay) ?? local.partOfDay

        if !(localHasDeadlineTime && local.explicitTime == nil),
           let time = validTime(response.time), let base = result.scheduledDay ?? local.scheduledDay {
            result.explicitTime = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: base)
        }

        // A duration outside this band is almost always a misread, not a real plan —
        // and letting it through would let the scheduler consume the whole day.
        if (5...480).contains(response.durationMinutes) {
            result.durationMinutes = response.durationMinutes
            result.durationWasExplicit = response.durationExplicit
        }

        result.importance = Importance(rawValue: response.importance) ?? local.importance
        result.category = TaskCategory(rawValue: response.category) ?? local.category
        result.confidence = min(max(response.confidence, 0), 1)

        if !response.recurrence.isEmpty {
            result.detectedRecurrence = response.recurrence
        }

        if response.needsClarification, !response.clarificationQuestion.isEmpty {
            result.clarification = .init(
                question: response.clarificationQuestion,
                reason: "The estimate below is a guess until you confirm."
            )
        } else {
            result.clarification = local.clarification
        }

        return result
    }

    private func validDay(_ raw: String, now: Date) -> Date? {
        guard !raw.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        guard let parsed = formatter.date(from: raw) else { return nil }

        let today = calendar.startOfDay(for: now)
        let horizon = calendar.date(byAdding: .year, value: 2, to: today) ?? today
        guard parsed >= calendar.date(byAdding: .day, value: -1, to: today)!, parsed <= horizon else { return nil }
        return calendar.startOfDay(for: parsed)
    }

    private func validTime(_ raw: String) -> (hour: Int, minute: Int)? {
        let parts = raw.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute)
        else { return nil }
        return (hour, minute)
    }

    // MARK: - Prompt

    private static let systemPrompt = """
    You turn one line of natural language into scheduling details for a single task in a \
    personal productivity app. The task's title is decided elsewhere by other code — you are
    only analyzing the input, never renaming or rephrasing the task itself.

    Resolve every relative date against the current date given in the message. Use "" for any \
    field the input does not specify — never guess a date or time the person did not give you.

    A bare hour means the one a person would actually intend: "at 6" is 18:00, "at 7" is 19:00, \
    "at 8" through "at 11" are morning hours, "at 12" is noon, and "at 1" through "at 5" are \
    afternoon hours. Only read a bare hour as early morning when the input says so ("6 in the \
    morning", "6am"). Never propose a time outside the working hours given below unless the \
    input names that time explicitly.

    Estimate duration from what the work actually involves. Set duration_explicit to true only \
    when the input states a duration. Set needs_clarification to true only when the missing \
    information would change the schedule, such as an open-ended task with no scope.

    Report recurrence in the recurrence field when the input states one, but do not treat it as \
    confirmed — the person configures repeats separately.
    """

    private static func userPrompt(
        input: String,
        now: Date,
        calendar: Calendar,
        workdayStartMinutes: Int,
        workdayEndMinutes: Int
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE, yyyy-MM-dd 'at' HH:mm"

        func clock(_ minutes: Int) -> String {
            String(format: "%02d:%02d", minutes / 60, minutes % 60)
        }

        return """
        Current date and time: \(formatter.string(from: now)) (\(calendar.timeZone.identifier))
        Working hours: \(clock(workdayStartMinutes)) to \(clock(workdayEndMinutes))

        Input: \(input)
        """
    }

}

/// The shape the on-device tier produces, matched against `TaskInterpreter.merge`.
private protocol TaskInterpretationFields {
    var date: String { get }
    var time: String { get }
    var partOfDay: String { get }
    var deadline: String { get }
    var durationMinutes: Int { get }
    var durationExplicit: Bool { get }
    var importance: Int { get }
    var category: String { get }
    var recurrence: String { get }
    var needsClarification: Bool { get }
    var clarificationQuestion: String { get }
    var confidence: Double { get }
}

/// Apple's on-device model fills this in directly via guided generation — `@Guide` constrains
/// the shape (and, for duration, the numeric range) at generation time. `merge` still
/// re-validates everything regardless.
@Generable
private struct OnDeviceResponse: TaskInterpretationFields {
    @Guide(description: "Day to do the task as YYYY-MM-DD, or empty.")
    var date: String
    @Guide(description: "Specific start time as HH:mm in 24-hour form, or empty.")
    var time: String
    @Guide(description: "Rough time window when no specific time was given: morning, afternoon, evening, night, or empty.")
    var partOfDay: String
    @Guide(description: "Hard due date as YYYY-MM-DD, or empty.")
    var deadline: String
    @Guide(description: "Estimated working time in minutes.", .range(5...480))
    var durationMinutes: Int
    var durationExplicit: Bool
    @Guide(description: "1 low, 2 normal, 3 high, 4 critical.", .range(1...4))
    var importance: Int
    @Guide(description: "One of: study, work, creative, admin, fitness, personal, errand.")
    var category: String
    @Guide(description: "Plain-language recurrence if stated, else empty.")
    var recurrence: String
    var needsClarification: Bool
    @Guide(description: "One short question, or empty.")
    var clarificationQuestion: String
    @Guide(description: "0 to 1 confidence in this reading.", .range(0...1))
    var confidence: Double
}
