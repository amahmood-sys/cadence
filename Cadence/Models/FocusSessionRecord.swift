import Foundation
import SwiftData

enum FocusPhaseKind: String, Codable, Sendable {
    case focus
    case shortBreak
    case longBreak

    var label: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Break"
        case .longBreak: "Long break"
        }
    }

    var isBreak: Bool { self != .focus }
}

struct FocusPhase: Identifiable, Hashable, Sendable {
    let id = UUID()
    let kind: FocusPhaseKind
    let minutes: Int
}

struct FocusPlan: Sendable {
    let phases: [FocusPhase]
    let structureName: String

    var focusPhases: [FocusPhase] { phases.filter { $0.kind == .focus } }
    var totalMinutes: Int { phases.reduce(0) { $0 + $1.minutes } }
    var focusMinutes: Int { focusPhases.reduce(0) { $0 + $1.minutes } }
}

@Model
final class FocusSessionRecord {
    var id: UUID = UUID()
    var startedAt: Date = Date()
    var endedAt: Date?
    var plannedMinutes: Int = 25
    var elapsedMinutes: Int = 0
    var completed: Bool = false
    var task: TaskItem?

    init(plannedMinutes: Int, task: TaskItem?) {
        self.plannedMinutes = plannedMinutes
        self.task = task
    }
}
