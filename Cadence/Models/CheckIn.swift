import Foundation
import SwiftData

/// One day's record for a habit. `date` is normalized to the start of day at creation — the
/// calendar cell this belongs to, not the moment it was logged.
@Model
final class CheckIn {
    var id: UUID = UUID()
    var date: Date = Date()
    /// Ignored for `.checkIn` habits, where the row's existence alone means "done that day".
    /// The actual number for numeric habits — minutes, miles, calories, dollars, or a custom unit.
    var value: Double = 1
    var note: String = ""
    var createdAt: Date = Date()

    /// Inverse and delete rule live on `Habit.checkIns`.
    var habit: Habit?

    init(date: Date, value: Double = 1, note: String = "", calendar: Calendar = .current) {
        self.date = calendar.startOfDay(for: date)
        self.value = value
        self.note = note
    }
}
