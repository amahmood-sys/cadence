import Foundation
import SwiftData

enum ReminderContentKind: String, Codable, CaseIterable, Sendable {
    case quote
    case custom

    var label: String {
        switch self {
        case .quote: "A quote"
        case .custom: "Your own message"
        }
    }
}

enum ReminderRepeat: String, Codable, CaseIterable, Sendable {
    case daily
    case weekdays
    case random

    var label: String {
        switch self {
        case .daily: "Every day"
        case .weekdays: "Weekdays"
        case .random: "Random time each day"
        }
    }
}

/// A user- or AI-created scheduled notification, distinct from the built-in reflection prompt
/// and task reminders. The AI only ever proposes one of these — `ReminderInterpreter` reads
/// free text, but every field lands here validated, and nothing fires until the rule is saved.
@Model
final class ReminderRule {
    var id: UUID = UUID()
    var title: String = ""
    var contentKindRaw: String = ReminderContentKind.quote.rawValue
    /// Used only when `contentKind == .custom`.
    var message: String = ""
    var repeatRaw: String = ReminderRepeat.daily.rawValue
    var hour: Int = 9
    var minute: Int = 0
    /// Used only when `repeatPattern == .random` — the notification lands somewhere in this
    /// window rather than at `hour`/`minute`.
    var windowStartMinutes: Int = 9 * 60
    var windowEndMinutes: Int = 21 * 60
    var isEnabled: Bool = true
    var createdByAI: Bool = false
    var createdAt: Date = Date()

    init(
        title: String,
        contentKind: ReminderContentKind = .quote,
        message: String = "",
        repeatPattern: ReminderRepeat = .daily,
        hour: Int = 9,
        minute: Int = 0,
        windowStartMinutes: Int = 9 * 60,
        windowEndMinutes: Int = 21 * 60,
        createdByAI: Bool = false
    ) {
        self.title = title
        self.contentKindRaw = contentKind.rawValue
        self.message = message
        self.repeatRaw = repeatPattern.rawValue
        self.hour = hour
        self.minute = minute
        self.windowStartMinutes = windowStartMinutes
        self.windowEndMinutes = windowEndMinutes
        self.createdByAI = createdByAI
    }

    var contentKind: ReminderContentKind {
        get { ReminderContentKind(rawValue: contentKindRaw) ?? .quote }
        set { contentKindRaw = newValue.rawValue }
    }

    var repeatPattern: ReminderRepeat {
        get { ReminderRepeat(rawValue: repeatRaw) ?? .daily }
        set { repeatRaw = newValue.rawValue }
    }

    var timeLabel: String {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let date = Calendar.current.date(from: components) ?? Date()
        return Format.clock(date)
    }

    var windowLabel: String {
        var start = DateComponents()
        start.hour = windowStartMinutes / 60
        start.minute = windowStartMinutes % 60
        var end = DateComponents()
        end.hour = windowEndMinutes / 60
        end.minute = windowEndMinutes % 60
        let calendar = Calendar.current
        let startDate = calendar.date(from: start) ?? Date()
        let endDate = calendar.date(from: end) ?? Date()
        return "\(Format.clock(startDate)) – \(Format.clock(endDate))"
    }
}
