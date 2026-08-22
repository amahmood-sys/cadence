import Foundation

enum PriorityEngine {
    /// Ranks open work. Deadline proximity dominates, then stated importance, then how long
    /// something has been pushed — a task postponed repeatedly is usually mis-scheduled, not unimportant.
    static func score(_ task: TaskItem, now: Date = Date()) -> Double {
        var score = Double(task.importance.rawValue) * 20

        if let due = task.dueDate {
            let hours = due.timeIntervalSince(now) / 3600
            if hours <= 0 {
                score += 100
            } else if hours < 24 {
                score += 70
            } else if hours < 72 {
                score += 40
            } else {
                score += max(0, 30 - hours / 24)
            }
        }

        if let start = task.scheduledStart, Calendar.current.isDateInToday(start) {
            score += 25
        }

        score += Double(min(task.postponedCount, 5)) * 6
        return score
    }

    static func explanation(for task: TaskItem, now: Date = Date()) -> String? {
        var reasons: [String] = []

        if let due = task.dueDate {
            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: due).day ?? 0
            if days <= 0 { reasons.append("due today") }
            else if days == 1 { reasons.append("due tomorrow") }
            else if days <= 3 { reasons.append("due in \(days) days") }
        }

        if task.importance >= .high {
            reasons.append("marked \(task.importance.label.lowercased())")
        }

        if task.postponedCount >= 2 {
            reasons.append("postponed \(task.postponedCount) times")
        }

        guard !reasons.isEmpty else { return nil }
        return reasons.joined(separator: " + ")
    }

    static func ranked(_ tasks: [TaskItem], now: Date = Date()) -> [TaskItem] {
        tasks.sorted { score($0, now: now) > score($1, now: now) }
    }
}
