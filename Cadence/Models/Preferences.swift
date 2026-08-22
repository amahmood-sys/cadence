import Foundation
import SwiftData

enum DashboardModule: String, Codable, CaseIterable, Identifiable, Sendable {
    case summary
    case timeline
    case priorities
    case unscheduled
    case reflectionPrompt

    var id: String { rawValue }

    var label: String {
        switch self {
        case .summary: "Day summary"
        case .timeline: "Timeline"
        case .priorities: "Priorities"
        case .unscheduled: "Needs scheduling"
        case .reflectionPrompt: "Reflection prompt"
        }
    }
}

@Model
final class Preferences {
    var id: UUID = UUID()
    var workdayStartMinutes: Int = 9 * 60
    var workdayEndMinutes: Int = 21 * 60
    var minimumBreakMinutes: Int = 10
    var aiEnabled: Bool = true
    var shareReflectionsWithAI: Bool = false
    var calendarEnabled: Bool = true
    var notificationsEnabled: Bool = true
    var reflectionPromptEnabled: Bool = true
    /// Minutes from midnight for the evening reflection nudge.
    var reflectionPromptMinutes: Int = 21 * 60
    var dashboardModuleOrder: [String] = DashboardModule.allCases.map(\.rawValue)
    var hiddenModules: [String] = []

    init() {}

    var workdayStart: DateComponents {
        DateComponents(hour: workdayStartMinutes / 60, minute: workdayStartMinutes % 60)
    }

    var workdayEnd: DateComponents {
        DateComponents(hour: workdayEndMinutes / 60, minute: workdayEndMinutes % 60)
    }

    var visibleModules: [DashboardModule] {
        dashboardModuleOrder
            .compactMap(DashboardModule.init(rawValue:))
            .filter { !hiddenModules.contains($0.rawValue) }
    }

    func setModule(_ module: DashboardModule, visible: Bool) {
        if visible {
            hiddenModules.removeAll { $0 == module.rawValue }
        } else if !hiddenModules.contains(module.rawValue) {
            hiddenModules.append(module.rawValue)
        }
    }

    func moveModules(from offsets: IndexSet, to destination: Int) {
        var order = dashboardModuleOrder
        order.move(fromOffsets: offsets, toOffset: destination)
        dashboardModuleOrder = order
    }
}
