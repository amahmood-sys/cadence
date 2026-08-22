import Foundation

enum FocusStructure: String, CaseIterable, Identifiable {
    case pomodoro25
    case balanced30
    case deep45
    case deep50
    case single

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pomodoro25: "25 / 5"
        case .balanced30: "30 / 5"
        case .deep45: "45 / 10"
        case .deep50: "50 / 10"
        case .single: "One block"
        }
    }

    var focusMinutes: Int {
        switch self {
        case .pomodoro25: 25
        case .balanced30: 30
        case .deep45: 45
        case .deep50: 50
        case .single: .max
        }
    }

    var breakMinutes: Int {
        switch self {
        case .pomodoro25, .balanced30: 5
        case .deep45, .deep50: 10
        case .single: 0
        }
    }
}

enum FocusPlanner {
    static func plan(totalMinutes: Int, structure: FocusStructure) -> FocusPlan {
        guard structure != .single, totalMinutes > structure.focusMinutes else {
            return FocusPlan(
                phases: [FocusPhase(kind: .focus, minutes: max(5, totalMinutes))],
                structureName: structure.label
            )
        }

        var phases: [FocusPhase] = []
        var remaining = totalMinutes
        var completedBlocks = 0

        while remaining > 0 {
            let focus = min(structure.focusMinutes, remaining)
            phases.append(FocusPhase(kind: .focus, minutes: focus))
            remaining -= focus
            completedBlocks += 1

            guard remaining > 0 else { break }
            // A longer breather after three blocks keeps the back half of a long task usable.
            let isLongBreak = completedBlocks % 3 == 0
            phases.append(FocusPhase(
                kind: isLongBreak ? .longBreak : .shortBreak,
                minutes: isLongBreak ? structure.breakMinutes * 2 : structure.breakMinutes
            ))
        }

        return FocusPlan(phases: phases, structureName: structure.label)
    }

    static func recommendedStructure(totalMinutes: Int, category: TaskCategory) -> FocusStructure {
        if totalMinutes <= 30 { return .single }
        switch category {
        case .creative, .work:
            return totalMinutes >= 90 ? .deep50 : .deep45
        case .study:
            return totalMinutes >= 120 ? .deep45 : .pomodoro25
        case .admin, .errand, .personal:
            return .balanced30
        case .fitness:
            return .single
        }
    }
}
