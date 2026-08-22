import Foundation
import SwiftData

enum ReflectionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case morning
    case evening

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morning: "Morning"
        case .evening: "Evening"
        }
    }

    var invitation: String {
        switch self {
        case .morning: "Set up the day."
        case .evening: "Reflect before sleep."
        }
    }

    var symbol: String {
        switch self {
        case .morning: "sun.horizon"
        case .evening: "moon.stars"
        }
    }

    /// The hour from which this session is the one being offered.
    var startHour: Int {
        switch self {
        case .morning: 0
        case .evening: 17
        }
    }
}

enum SleepQuality: String, CaseIterable, Identifiable, Sendable {
    case restful = "Restful"
    case broken = "Broken"
    case poor = "Poor"

    var id: String { rawValue }
    var label: String { rawValue == "Restful" ? "Restful sleep" : "\(rawValue) sleep" }
}

enum FocusArea: String, CaseIterable, Identifiable, Sendable {
    case work = "Work"
    case learning = "Learning"
    case health = "Health"
    case creative = "Creative"
    case people = "People"
    case rest = "Rest"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .work: "briefcase"
        case .learning: "book"
        case .health: "heart"
        case .creative: "hammer"
        case .people: "person.2"
        case .rest: "leaf"
        }
    }
}

@Model
final class Reflection {
    var id: UUID = UUID()
    var date: Date = Date()
    /// Wall-clock time the entry was started, as distinct from `date`, which is the day it
    /// belongs to. Drives the timestamp header and the time-of-day title.
    var createdAt: Date = Date()
    var kindRaw: String = ReflectionKind.evening.rawValue
    /// Last local edit. Used by sync to decide which side wins when both devices changed.
    var updatedAt: Date = Date()

    // Morning
    var sleepQuality: String = ""
    var focusAreas: [String] = []
    var plannedWork: String = ""

    // Evening
    var accomplishments: String = ""
    var difficulties: String = ""
    var feelings: String = ""
    var improvements: String = ""

    // Stored under the original property names so adding sections stayed a purely additive
    // schema change; the readable aliases below carry the current meaning.
    var analysisFacts: [String] = []          // Today's snapshot
    var analysisWentWell: [String] = []       // What went well
    var analysisPatterns: [String] = []       // What we learned
    var analysisSuggestions: [String] = []    // Tomorrow
    var analysisGeneratedAt: Date?
    var analysisWasLocal: Bool = false

    init(date: Date = Date(), kind: ReflectionKind = .evening) {
        self.date = Calendar.current.startOfDay(for: date)
        self.createdAt = date
        self.kindRaw = kind.rawValue
    }

    var kind: ReflectionKind {
        get { ReflectionKind(rawValue: kindRaw) ?? .evening }
        set { kindRaw = newValue.rawValue }
    }

    var snapshotText: String {
        get { analysisFacts.first ?? "" }
        set { analysisFacts = newValue.isEmpty ? [] : [newValue] }
    }

    var wentWellText: String {
        get { analysisWentWell.first ?? "" }
        set { analysisWentWell = newValue.isEmpty ? [] : [newValue] }
    }

    var learnedText: String {
        get { analysisPatterns.first ?? "" }
        set { analysisPatterns = newValue.isEmpty ? [] : [newValue] }
    }

    var tomorrowText: String {
        get { analysisSuggestions.first ?? "" }
        set { analysisSuggestions = newValue.isEmpty ? [] : [newValue] }
    }

    /// Title used when reading the entry back. This matches the session, not the clock —
    /// a morning entry written late is still the morning entry.
    var timeOfDayTitle: String {
        kind == .morning ? "morning." : "evening."
    }

    var timestampLabel: String {
        let time = createdAt.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "Today at \(time)" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday at \(time)" }
        return "\(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) at \(time)"
    }

    var hasContent: Bool {
        switch kind {
        case .morning:
            !sleepQuality.isEmpty || !focusAreas.isEmpty
                || !plannedWork.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .evening:
            [accomplishments, difficulties, feelings, improvements]
                .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    var hasAnalysis: Bool { analysisGeneratedAt != nil }

    /// Short chips for the completed-state card, mirroring how a finished entry reads back.
    var summaryChips: [String] {
        switch kind {
        case .morning:
            var chips: [String] = []
            if let quality = SleepQuality(rawValue: sleepQuality) { chips.append(quality.label) }
            chips.append(contentsOf: focusAreas)
            return chips
        case .evening:
            return [accomplishments, feelings, difficulties, improvements]
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .prefix(1)
                .map { String($0.prefix(80)) }
        }
    }

    /// The question set for this session, paired with the answers, for reading back.
    var answeredPrompts: [(question: String, answer: String)] {
        switch kind {
        case .morning:
            [
                ("How well did you sleep?", SleepQuality(rawValue: sleepQuality)?.label ?? ""),
                ("What's your main focus for today?", focusAreas.joined(separator: ", ")),
                ("What do you plan to do today?", plannedWork),
            ]
        case .evening:
            [
                ("How did the day go?", accomplishments),
                ("What got in the way?", difficulties),
                ("How did you feel, and why?", feelings),
                ("What would you change tomorrow?", improvements),
            ]
        }
    }
}
