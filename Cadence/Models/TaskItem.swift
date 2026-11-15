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

enum TaskRepeat: String, Codable, CaseIterable, Sendable {
    case never
    case daily
    case weekdays
    case weekly
    case monthly
    case custom

    var label: String {
        switch self {
        case .never: "Never"
        case .daily: "Every day"
        case .weekdays: "Weekdays"
        case .weekly: "Every week"
        case .monthly: "Every month"
        case .custom: "Custom"
        }
    }

    /// The next occurrence strictly after `date`, keeping its time of day. `custom` needs the
    /// task's own interval settings, so it goes through `RepeatUnit.next` instead.
    func next(after date: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .never, .custom: return nil
        case .daily: return calendar.date(byAdding: .day, value: 1, to: date)
        case .weekly: return calendar.date(byAdding: .weekOfYear, value: 1, to: date)
        case .monthly: return calendar.date(byAdding: .month, value: 1, to: date)
        case .weekdays:
            var next = date
            repeat {
                guard let d = calendar.date(byAdding: .day, value: 1, to: next) else { return nil }
                next = d
            } while calendar.isDateInWeekend(next)
            return next
        }
    }
}

enum RepeatUnit: String, Codable, CaseIterable, Sendable {
    case day
    case week
    case month

    func label(count: Int) -> String {
        let word = switch self { case .day: "day"; case .week: "week"; case .month: "month" }
        return count == 1 ? word : "\(word)s"
    }

    /// Every `interval` units after `date`. For weeks, `weekdays` (Calendar numbering, 1 = Sunday)
    /// picks days inside each active week; empty means the same weekday as `date`.
    func next(after date: Date, interval: Int, weekdays: Set<Int>, calendar: Calendar = .current) -> Date? {
        let interval = max(1, interval)
        switch self {
        case .day: return calendar.date(byAdding: .day, value: interval, to: date)
        case .month: return calendar.date(byAdding: .month, value: interval, to: date)
        case .week:
            guard !weekdays.isEmpty,
                  let anchorWeek = calendar.dateInterval(of: .weekOfYear, for: date)?.start
            else { return calendar.date(byAdding: .weekOfYear, value: interval, to: date) }
            // Walk forward a day at a time; at most one full cycle plus a week is ever needed.
            for offset in 1...(7 * interval + 7) {
                guard let candidate = calendar.date(byAdding: .day, value: offset, to: date),
                      weekdays.contains(calendar.component(.weekday, from: candidate)),
                      let week = calendar.dateInterval(of: .weekOfYear, for: candidate)?.start
                else { continue }
                let weeksApart = calendar.dateComponents([.day], from: anchorWeek, to: week).day.map { Int(($0 + 3) / 7) } ?? 0
                if weeksApart % interval == 0 { return candidate }
            }
            return nil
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

    /// The EventKit event mirroring this task's scheduled time, in the dedicated "Cadence"
    /// calendar — nil until the task has both a time and calendar-sync turned on.
    var calendarEventID: String?

    /// Only the newest task in a series carries the rule; completing it hands the rule on.
    var repeatRaw: String = TaskRepeat.never.rawValue
    /// Custom repeats only. Weekdays are a comma list ("2,4,6") rather than an array so the
    /// field stays a plain CloudKit string.
    var repeatInterval: Int = 1
    var repeatUnitRaw: String = RepeatUnit.week.rawValue
    var repeatWeekdaysRaw: String = ""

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

    var repeatRule: TaskRepeat {
        get { TaskRepeat(rawValue: repeatRaw) ?? .never }
        set { repeatRaw = newValue.rawValue; updatedAt = Date() }
    }

    var repeatUnit: RepeatUnit {
        get { RepeatUnit(rawValue: repeatUnitRaw) ?? .week }
        set { repeatUnitRaw = newValue.rawValue; updatedAt = Date() }
    }

    var repeatWeekdays: Set<Int> {
        get { Set(repeatWeekdaysRaw.split(separator: ",").compactMap { Int($0) }) }
        set { repeatWeekdaysRaw = newValue.sorted().map(String.init).joined(separator: ","); updatedAt = Date() }
    }

    func nextRepeatDate(after date: Date) -> Date? {
        repeatRule == .custom
            ? repeatUnit.next(after: date, interval: repeatInterval, weekdays: repeatWeekdays)
            : repeatRule.next(after: date)
    }

    /// The following task in the series, unsaved and uninserted. Nil for one-off or untimed tasks.
    func nextOccurrence() -> TaskItem? {
        guard let start = scheduledStart, var nextStart = nextRepeatDate(after: start) else { return nil }
        // A daily task ticked off days late continues from today, not from a day already gone.
        let today = Calendar.current.startOfDay(for: Date())
        while nextStart < today, let later = nextRepeatDate(after: nextStart), later > nextStart { nextStart = later }
        let next = TaskItem(title: title, details: details, estimatedMinutes: estimatedMinutes,
                            importance: importance, category: category)
        next.hasEstimate = hasEstimate
        next.source = .manual
        next.repeatRaw = repeatRaw
        next.repeatInterval = repeatInterval
        next.repeatUnitRaw = repeatUnitRaw
        next.repeatWeekdaysRaw = repeatWeekdaysRaw
        next.schedule(start: nextStart, end: nextStart.addingTimeInterval(
            (scheduledEnd ?? start.addingTimeInterval(estimatedDuration)).timeIntervalSince(start)))
        return next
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
