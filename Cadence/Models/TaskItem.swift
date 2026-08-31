import Foundation
import SwiftData

enum TaskStatus: String, Codable, CaseIterable, Sendable {
    case inbox
    case scheduled
    case inProgress
    case completed
    case skipped
    case cancelled

    var label: String {
        switch self {
        case .inbox: "Inbox"
        case .scheduled: "Scheduled"
        case .inProgress: "In Progress"
        case .completed: "Completed"
        case .skipped: "Skipped"
        case .cancelled: "Cancelled"
        }
    }

    var isOpen: Bool {
        self == .inbox || self == .scheduled || self == .inProgress
    }
}

enum Importance: Int, Codable, CaseIterable, Sendable, Comparable {
    case low = 1
    case normal = 2
    case high = 3
    case critical = 4

    var label: String {
        switch self {
        case .low: "Low"
        case .normal: "Normal"
        case .high: "High"
        case .critical: "Critical"
        }
    }

    static func < (lhs: Importance, rhs: Importance) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum TaskCategory: String, Codable, CaseIterable, Sendable {
    case study
    case work
    case creative
    case admin
    case fitness
    case personal
    case errand

    var label: String {
        switch self {
        case .study: "Study"
        case .work: "Work"
        case .creative: "Creative"
        case .admin: "Admin"
        case .fitness: "Fitness"
        case .personal: "Personal"
        case .errand: "Errand"
        }
    }

    var symbol: String {
        switch self {
        case .study: "book"
        case .work: "briefcase"
        case .creative: "hammer"
        case .admin: "tray.full"
        case .fitness: "figure.run"
        case .personal: "heart"
        case .errand: "bag"
        }
    }
}

enum TaskSource: String, Codable, Sendable {
    case naturalLanguage
    case manual
}

@Model
final class TaskItem {
    #Index<TaskItem>([\.scheduledStart], [\.statusRaw])

    var id: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var scheduledStart: Date?
    var scheduledEnd: Date?
    var dueDate: Date?

    var estimatedMinutes: Int = 30
    /// False when the user declined to put a number on it. A flag beside the minutes rather
    /// than making them optional, so the schema change stays additive.
    var hasEstimate: Bool = true
    var actualMinutes: Int = 0

    var importanceRaw: Int = Importance.normal.rawValue
    var statusRaw: String = TaskStatus.inbox.rawValue
    var categoryRaw: String = TaskCategory.personal.rawValue
    var sourceRaw: String = TaskSource.naturalLanguage.rawValue

    var rawInput: String = ""
    var aiGenerated: Bool = false
    var aiConfidence: Double = 0
    var userAdjustedEstimate: Bool = false

    var completedAt: Date?
    var skippedAt: Date?
    var startedAt: Date?
    var postponedCount: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \FocusSessionRecord.task)
    var focusSessions: [FocusSessionRecord]? = []
    /// CloudKit requires relationship properties to be optional; everything else reads this.
    var focusSessionsList: [FocusSessionRecord] { focusSessions ?? [] }

    /// The inverse and delete rule live on `Goal.tasks` — deleting a goal un-links its tasks
    /// rather than deleting them, since the work they represent doesn't stop being real.
    var goal: Goal?

    /// The EventKit event mirroring this task's scheduled time, in the dedicated "Cadence"
    /// calendar — nil until the task has both a time and calendar-sync turned on.
    var calendarEventID: String?

    init(
        title: String,
        details: String = "",
        estimatedMinutes: Int = 30,
        importance: Importance = .normal,
        category: TaskCategory = .personal,
        dueDate: Date? = nil,
        rawInput: String = "",
        aiGenerated: Bool = false,
        aiConfidence: Double = 0
    ) {
        self.title = title
        self.details = details
        self.estimatedMinutes = estimatedMinutes
        self.importanceRaw = importance.rawValue
        self.categoryRaw = category.rawValue
        self.dueDate = dueDate
        self.rawInput = rawInput
        self.aiGenerated = aiGenerated
        self.aiConfidence = aiConfidence
    }

    var importance: Importance {
        get { Importance(rawValue: importanceRaw) ?? .normal }
        set { importanceRaw = newValue.rawValue; updatedAt = Date() }
    }

    var status: TaskStatus {
        get { TaskStatus(rawValue: statusRaw) ?? .inbox }
        set { statusRaw = newValue.rawValue; updatedAt = Date() }
    }

    var category: TaskCategory {
        get { TaskCategory(rawValue: categoryRaw) ?? .personal }
        set { categoryRaw = newValue.rawValue; updatedAt = Date() }
    }

    var source: TaskSource {
        get { TaskSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    /// Nil when the task carries no duration. Everything user-facing reads this, never
    /// `estimatedMinutes` directly, so "no duration" never displays as a made-up number.
    var estimate: Int? {
        get { hasEstimate ? estimatedMinutes : nil }
        set {
            hasEstimate = newValue != nil
            if let newValue { estimatedMinutes = newValue }
            updatedAt = Date()
        }
    }

    var estimatedDuration: TimeInterval { TimeInterval(estimatedMinutes * 60) }

    var isScheduledToday: Bool {
        guard let start = scheduledStart else { return false }
        return Calendar.current.isDateInToday(start)
    }

    func schedule(start: Date, end: Date) {
        scheduledStart = start
        scheduledEnd = end
        if status == .inbox { status = .scheduled }
        updatedAt = Date()
    }

    func complete(at date: Date = Date()) {
        status = .completed
        completedAt = date
        let logged = focusSessionsList.reduce(0) { $0 + $1.elapsedMinutes }
        if logged > 0 {
            actualMinutes = logged
        } else if let startedAt {
            actualMinutes = max(1, Int(date.timeIntervalSince(startedAt) / 60))
        }
        updatedAt = date
    }
}
