import Foundation
import SwiftData

enum HabitUnitType: String, Codable, CaseIterable, Sendable {
    case checkIn
    case time
    case distance
    case calories
    case money
    case custom

    var label: String {
        switch self {
        case .checkIn: "Check-in"
        case .time: "Time"
        case .distance: "Distance"
        case .calories: "Calories"
        case .money: "Money"
        case .custom: "Custom"
        }
    }
}

enum HabitFrequency: String, Codable, CaseIterable, Sendable {
    case daily
    case weekly
    case custom

    var label: String {
        switch self {
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .custom: "Custom days"
        }
    }
}

@Model
final class Habit {
    var id: UUID = UUID()
    var name: String = ""
    var icon: String = "checkmark.circle"
    var colorHex: String = "4B5D73"

    var unitTypeRaw: String = HabitUnitType.checkIn.rawValue
    /// Only read when `unitType == .custom` — the label a numeric value is counted in, e.g. "pages".
    var customUnitLabel: String = ""

    var frequencyRaw: String = HabitFrequency.daily.rawValue
    /// How many times per period counts as hit — "3" in "3x per week". Ignored for `.daily`,
    /// where every day is a target day.
    var targetCount: Int = 1
    /// Only read when `frequency == .custom` — 1 (Sunday) through 7 (Saturday), matching
    /// `Calendar.Component.weekday`.
    var customWeekdays: [Int] = []

    var createdAt: Date = Date()
    var archived: Bool = false

    /// Delete rule lives here, not on `CheckIn.habit` — a check-in has no meaning without the
    /// habit it logs, unlike a task that outlives a deleted goal.
    @Relationship(deleteRule: .cascade, inverse: \CheckIn.habit)
    var checkInsStorage: [CheckIn]?

    /// CloudKit mirroring requires every to-many relationship to be Optional at the storage
    /// layer; this keeps the non-optional array the rest of the app already relies on.
    var checkIns: [CheckIn] {
        checkInsStorage ?? []
    }

    init(
        name: String,
        icon: String = "checkmark.circle",
        colorHex: String = "4B5D73",
        unitType: HabitUnitType = .checkIn,
        customUnitLabel: String = "",
        frequency: HabitFrequency = .daily,
        targetCount: Int = 1,
        customWeekdays: [Int] = []
    ) {
        self.name = name
        self.icon = icon
        self.colorHex = colorHex
        self.unitTypeRaw = unitType.rawValue
        self.customUnitLabel = customUnitLabel
        self.frequencyRaw = frequency.rawValue
        self.targetCount = targetCount
        self.customWeekdays = customWeekdays
    }

    var unitType: HabitUnitType {
        get { HabitUnitType(rawValue: unitTypeRaw) ?? .checkIn }
        set { unitTypeRaw = newValue.rawValue }
    }

    var frequency: HabitFrequency {
        get { HabitFrequency(rawValue: frequencyRaw) ?? .daily }
        set { frequencyRaw = newValue.rawValue }
    }

    /// Whether `date` is a day this habit is supposed to be done on — every day for `.daily`,
    /// every day for `.weekly` (the target is a count within the window, not specific days), or
    /// only the chosen weekdays for `.custom`.
    func isTargetDay(_ date: Date, calendar: Calendar = .current) -> Bool {
        switch frequency {
        case .daily, .weekly:
            return true
        case .custom:
            return customWeekdays.contains(calendar.component(.weekday, from: date))
        }
    }
}
