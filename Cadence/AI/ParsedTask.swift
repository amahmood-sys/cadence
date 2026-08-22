import Foundation

enum PartOfDay: String, Codable, Sendable {
    case morning
    case afternoon
    case evening
    case night

    var label: String {
        switch self {
        case .morning: "Morning"
        case .afternoon: "Afternoon"
        case .evening: "Evening"
        case .night: "Night"
        }
    }

    /// Preferred window for this part of the day, in minutes from midnight.
    var window: (start: Int, end: Int) {
        switch self {
        case .morning: (9 * 60, 12 * 60)
        case .afternoon: (13 * 60, 17 * 60)
        case .evening: (18 * 60, 21 * 60)
        case .night: (19 * 60, 22 * 60)
        }
    }
}

enum ParseSource: String, Sendable {
    case local
    case ai

    var label: String {
        switch self {
        case .local: "On-device"
        case .ai: "AI"
        }
    }
}

struct ParsedTask: Sendable {
    var title: String
    var details: String = ""
    var scheduledDay: Date?
    var explicitTime: Date?
    var partOfDay: PartOfDay?
    var deadline: Date?
    var durationMinutes: Int
    var durationWasExplicit: Bool = false
    var importance: Importance = .normal
    var category: TaskCategory = .personal
    var confidence: Double = 0.5
    var detectedRecurrence: String?
    var clarification: Clarification?
    var source: ParseSource = .local

    struct Clarification: Sendable {
        var question: String
        var reason: String
    }

    var isUsable: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
