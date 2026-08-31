import Foundation
import SwiftData

enum GoalCategory: String, Codable, CaseIterable, Sendable {
    case school
    case career
    case personal

    var label: String {
        switch self {
        case .school: "School"
        case .career: "Career"
        case .personal: "Personal"
        }
    }

    var symbol: String {
        switch self {
        case .school: "book"
        case .career: "briefcase"
        case .personal: "heart"
        }
    }
}

enum GoalStatus: String, Codable, CaseIterable, Sendable {
    case active
    case completed
    case abandoned

    var label: String {
        switch self {
        case .active: "Active"
        case .completed: "Completed"
        case .abandoned: "Abandoned"
        }
    }
}

@Model
final class Goal {
    var id: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var targetDate: Date?
    var createdAt: Date = Date()

    var categoryRaw: String = GoalCategory.personal.rawValue
    var statusRaw: String = GoalStatus.active.rawValue

    /// Delete rule lives here, not on `TaskItem.goal` — deleting a goal un-links its tasks
    /// rather than deleting them, since the work they represent doesn't stop being real.
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.goal)
    var tasks: [TaskItem]? = []
    /// CloudKit requires relationship properties to be optional; everything else reads this.
    var tasksList: [TaskItem] { tasks ?? [] }

    init(
        title: String,
        details: String = "",
        targetDate: Date? = nil,
        category: GoalCategory = .personal
    ) {
        self.title = title
        self.details = details
        self.targetDate = targetDate
        self.categoryRaw = category.rawValue
    }

    var category: GoalCategory {
        get { GoalCategory(rawValue: categoryRaw) ?? .personal }
        set { categoryRaw = newValue.rawValue }
    }

    var status: GoalStatus {
        get { GoalStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    /// Fraction of linked tasks completed, 0 when there's nothing linked yet — never invented,
    /// same as the reflection layer never invents a pattern from thin data.
    var progress: Double {
        let tasks = tasksList
        guard !tasks.isEmpty else { return 0 }
        return Double(tasks.filter { $0.status == .completed }.count) / Double(tasks.count)
    }
}
