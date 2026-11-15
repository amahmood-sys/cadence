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
    /// Off by default — writing events into a person's calendar is a bigger step than reading
    /// it for conflicts, so this starts opt-in rather than silently on.
    var calendarSyncEnabled: Bool = false
    var notificationsEnabled: Bool = true
    var reflectionPromptEnabled: Bool = true
    /// Minutes from midnight for the evening reflection nudge.
    var reflectionPromptMinutes: Int = 21 * 60
    /// A quote at an unpredictable moment reads as a genuine nudge; a quote at 9:00 sharp every
    /// day reads as an alarm. The window bounds it to waking hours.
    var randomQuoteNotificationsEnabled: Bool = false
    var randomQuoteWindowStartMinutes: Int = 9 * 60
    var randomQuoteWindowEndMinutes: Int = 21 * 60
    var dailyMotivationEnabled: Bool = false
    /// Minutes from midnight for the daily motivational quote.
    var dailyMotivationMinutes: Int = 8 * 60
    var dashboardModuleOrder: [String] = DashboardModule.allCases.map(\.rawValue)
    var hiddenModules: [String] = []
    var themeRawValue: String = AppTheme.slate.rawValue
    /// Focus Recording: any touch other than Hold to end breaks the session.
    var focusStrictMode: Bool = false

    /// Picks the survivor when iCloud brings in a second record (see `RootView`). Records from
    /// before this existed read as `.distantPast`, so an established one beats a fresh device's.
    var createdAt: Date = Date.distantPast

    init() { createdAt = Date() }

    var theme: AppTheme {
        get { AppTheme(rawValue: themeRawValue) ?? .slate }
        set { themeRawValue = newValue.rawValue }
    }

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
