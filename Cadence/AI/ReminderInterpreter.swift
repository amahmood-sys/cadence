import Foundation
import FoundationModels

/// Turns a free-text description into a validated `ReminderRule`. Reading an open-ended request
/// like "ping me at random with something stoic in the evenings" needs a real model — there's no
/// deterministic fallback the way task capture has `LocalTaskParser`. Apple's on-device model
/// covers that now on eligible hardware with no key needed at all; a configured DeepSeek key is
/// the fallback for everyone else. Every field either tier returns is still re-validated before
/// a rule is built; nothing here is trusted blindly.
struct ReminderInterpreter {
    var client: AIClient?

    struct Proposal {
        var title: String
        var contentKind: ReminderContentKind
        var message: String
        var repeatPattern: ReminderRepeat
        var hour: Int
        var minute: Int
        var windowStartMinutes: Int
        var windowEndMinutes: Int
    }

    enum InterpreterError: LocalizedError {
        case couldNotUnderstand
        case noAIAvailable

        var errorDescription: String? {
            switch self {
            case .couldNotUnderstand:
                "Couldn't turn that into a reminder. Try naming a time or saying \"random\", and what it should say."
            case .noAIAvailable:
                "This needs either Apple's on-device model or a DeepSeek key in Settings — describing a reminder in your own words isn't something the deterministic parser can do."
            }
        }
    }

    func interpret(_ input: String, now: Date = Date(), calendar: Calendar = .current) async throws -> Proposal {
        if OnDeviceModel.isAvailable {
            do {
                let response = try await OnDeviceModel.respond(
                    instructions: Self.systemPrompt,
                    prompt: Self.userPrompt(input: input, now: now, calendar: calendar),
                    as: OnDeviceReminderResponse.self
                )
                return validate(response)
            } catch {
                // Falls through to the DeepSeek tier rather than giving up on-device unavailability.
            }
        }

        guard let client else { throw InterpreterError.noAIAvailable }

        let response = try await client.structured(
            system: Self.systemPrompt,
            user: Self.userPrompt(input: input, now: now, calendar: calendar),
            schema: Self.schema,
            as: Response.self
        )
        return validate(response)
    }

    // MARK: - Validation

    /// The AI proposes; this decides. Every numeric field gets clamped into a valid range and
    /// every enum gets checked against the real case list rather than trusted as typed — the same
    /// validation regardless of which tier answered.
    private func validate(_ response: some ReminderFields) -> Proposal {
        let repeatPattern = ReminderRepeat(rawValue: response.repeatPattern) ?? .daily
        let contentKind = ReminderContentKind(rawValue: response.contentKind) ?? .quote

        let hour = (0...23).contains(response.hour) ? response.hour : 9
        let minute = (0...59).contains(response.minute) ? response.minute : 0

        var windowStart = (0...1439).contains(response.windowStartMinutes) ? response.windowStartMinutes : 9 * 60
        var windowEnd = (0...1439).contains(response.windowEndMinutes) ? response.windowEndMinutes : 21 * 60
        if windowEnd <= windowStart {
            windowStart = 9 * 60
            windowEnd = 21 * 60
        }

        let title = response.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = response.message.trimmingCharacters(in: .whitespacesAndNewlines)

        return Proposal(
            title: title.isEmpty ? "Reminder" : title,
            contentKind: contentKind,
            message: message,
            repeatPattern: repeatPattern,
            hour: hour,
            minute: minute,
            windowStartMinutes: windowStart,
            windowEndMinutes: windowEnd
        )
    }

    // MARK: - Prompt

    private static let systemPrompt = """
    You turn one line of natural language into a single scheduled local notification for a \
    personal productivity app.

    Decide content_kind: "quote" if the person wants a quote, motivation, or inspiration with no \
    specific wording of their own; "custom" if they gave you the actual words to send, or a \
    specific instruction to remind them of (e.g. "remind me to stretch" means custom, message \
    "Stretch").

    Decide repeat: "random" if they said "random", "randomly", "surprise me", or similar; \
    "weekdays" if they named weekdays or "workdays" or "the work week"; "daily" otherwise.

    For "random", set window_start_minutes and window_end_minutes to the span they described \
    (e.g. "during the day" is roughly 9:00–21:00, "mornings" is roughly 6:00–11:00, "evenings" is \
    roughly 17:00–22:00) — minutes from midnight. Ignore hour/minute for "random".

    For "daily" or "weekdays", set hour and minute to the specific time they gave, in 24-hour \
    time. If they gave no specific time, use a sensible default for what they described \
    (morning ≈ 8:00, evening ≈ 20:00, midday ≈ 12:00).

    title is a short label for a settings list, under 6 words, e.g. "Evening motivation" or \
    "Stretch reminder" — never the raw input restated.
    """

    private static func userPrompt(input: String, now: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE, yyyy-MM-dd 'at' HH:mm"

        return """
        Current date and time: \(formatter.string(from: now)) (\(calendar.timeZone.identifier))

        Input: \(input)
        """
    }

    private static let schema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": [
            "title", "content_kind", "message", "repeat", "hour", "minute",
            "window_start_minutes", "window_end_minutes",
        ],
        "properties": [
            "title": ["type": "string", "description": "Short label under 6 words."],
            "content_kind": ["type": "string", "enum": ["quote", "custom"]],
            "message": ["type": "string", "description": "The exact text to send, if content_kind is custom, else \"\"."],
            "repeat": ["type": "string", "enum": ["daily", "weekdays", "random"]],
            "hour": ["type": "integer", "description": "0–23, for daily/weekdays."],
            "minute": ["type": "integer", "description": "0–59, for daily/weekdays."],
            "window_start_minutes": ["type": "integer", "description": "Minutes from midnight, for random."],
            "window_end_minutes": ["type": "integer", "description": "Minutes from midnight, for random."],
        ],
    ]

    private struct Response: Decodable, ReminderFields {
        let title: String
        let contentKind: String
        let message: String
        let repeatPattern: String
        let hour: Int
        let minute: Int
        let windowStartMinutes: Int
        let windowEndMinutes: Int

        enum CodingKeys: String, CodingKey {
            case title, message, hour, minute
            case contentKind = "content_kind"
            case repeatPattern = "repeat"
            case windowStartMinutes = "window_start_minutes"
            case windowEndMinutes = "window_end_minutes"
        }
    }
}

/// The shape both AI tiers produce, so `validate` checks one way regardless of which model
/// answered.
private protocol ReminderFields {
    var title: String { get }
    var contentKind: String { get }
    var message: String { get }
    var repeatPattern: String { get }
    var hour: Int { get }
    var minute: Int { get }
    var windowStartMinutes: Int { get }
    var windowEndMinutes: Int { get }
}

/// Apple's on-device model fills this in directly via guided generation — `@Guide` constrains
/// the shape (and the numeric ranges) at generation time. `validate` still re-checks everything.
@Generable
private struct OnDeviceReminderResponse: ReminderFields {
    @Guide(description: "Short label under 6 words.")
    var title: String
    @Guide(description: "quote if no specific wording was given, custom if the person gave their own words.")
    var contentKind: String
    @Guide(description: "The exact text to send if contentKind is custom, else empty.")
    var message: String
    @Guide(description: "daily, weekdays, or random.")
    var repeatPattern: String
    @Guide(description: "Hour of day, 0-23, for daily/weekdays.", .range(0...23))
    var hour: Int
    @Guide(description: "Minute, 0-59, for daily/weekdays.", .range(0...59))
    var minute: Int
    @Guide(description: "Minutes from midnight marking the start of the window, for random.", .range(0...1439))
    var windowStartMinutes: Int
    @Guide(description: "Minutes from midnight marking the end of the window, for random.", .range(0...1439))
    var windowEndMinutes: Int
}
