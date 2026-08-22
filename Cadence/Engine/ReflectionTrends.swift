import Foundation

/// Longitudinal analysis computed entirely on device.
///
/// This is what makes "history stays local" and "AI still analyses my day" compatible: the
/// archive is read here, and only the short derived statements below are ever eligible to
/// leave the phone. No past journal text is passed on.
struct ReflectionTrends {
    var weeklyCompletion: [(weekStart: Date, rate: Double, sample: Int)] = []
    var estimationNotes: [String] = []
    var themes: [Theme] = []
    var streak: Int = 0
    var reflectionCount: Int = 0

    struct Theme: Identifiable {
        var id: String { label }
        let label: String
        let count: Int
        let phrasing: String
    }

    /// The statements safe to send to the AI layer: derived, aggregated, no verbatim text.
    var derivedStatements: [String] {
        var out: [String] = []

        if weeklyCompletion.count >= 2 {
            let recent = weeklyCompletion.suffix(4)
            let percentages = recent.map { "\(Int(($0.rate * 100).rounded()))%" }
            out.append("Weekly task completion, oldest to newest: \(percentages.joined(separator: ", ")).")
        }

        out.append(contentsOf: estimationNotes)
        out.append(contentsOf: themes.map(\.phrasing))

        if streak >= 3 {
            out.append("They have reflected \(streak) days in a row.")
        }

        return out
    }

    static func build(
        reflections: [Reflection],
        tasks: [TaskItem],
        profile: ProductivityProfile,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ReflectionTrends {
        var trends = ReflectionTrends()
        let written = reflections.filter(\.hasContent)
        trends.reflectionCount = written.count
        trends.estimationNotes = profile.allBiasDescriptions
        trends.weeklyCompletion = weeklyCompletion(tasks: tasks, now: now, calendar: calendar)
        trends.themes = themes(in: written)
        trends.streak = streak(in: written, now: now, calendar: calendar)
        return trends
    }

    private static func weeklyCompletion(
        tasks: [TaskItem],
        now: Date,
        calendar: Calendar
    ) -> [(weekStart: Date, rate: Double, sample: Int)] {
        var buckets: [Date: (done: Int, total: Int)] = [:]

        for task in tasks {
            guard let start = task.scheduledStart, task.status != .cancelled else { continue }
            guard let week = calendar.dateInterval(of: .weekOfYear, for: start)?.start else { continue }
            // Four weeks is enough to see a direction without letting one bad week dominate.
            guard let weeksAgo = calendar.dateComponents([.weekOfYear], from: week, to: now).weekOfYear,
                  weeksAgo <= 4, weeksAgo >= 0 else { continue }

            var bucket = buckets[week] ?? (0, 0)
            bucket.total += 1
            if task.status == .completed { bucket.done += 1 }
            buckets[week] = bucket
        }

        return buckets
            .filter { $0.value.total >= 3 }
            .sorted { $0.key < $1.key }
            .map { (weekStart: $0.key, rate: Double($0.value.done) / Double($0.value.total), sample: $0.value.total) }
    }

    /// Counts recurring themes by keyword across past entries. Crude next to a language model,
    /// but it runs locally, which is the entire point.
    private static let vocabulary: [(label: String, phrasing: String, terms: [String])] = [
        ("Starting big tasks", "difficulty getting started on large tasks", ["procrastinat", "put off", "couldn't start", "hard to start", "avoided", "kept delaying", "dragged"]),
        ("Tiredness", "being tired or short on sleep", ["tired", "exhausted", "sleep", "slept", "drained", "no energy", "fatigue"]),
        ("Distraction", "getting distracted", ["distract", "phone", "scrolling", "unfocused", "couldn't focus", "sidetracked"]),
        ("Overcommitting", "planning more than fits in a day", ["too much", "overwhelm", "ran out of time", "too many tasks", "unrealistic", "over-scheduled"]),
        ("Interruptions", "being interrupted by other people", ["interrupt", "meeting ran", "someone needed", "got pulled", "unexpected"]),
        ("Momentum", "having a productive, focused stretch", ["flow", "productive", "smashed", "great day", "momentum", "focused well", "in the zone"]),
    ]

    private static func themes(in reflections: [Reflection]) -> [Theme] {
        guard reflections.count >= 3 else { return [] }

        return vocabulary.compactMap { entry in
            let count = reflections.filter { reflection in
                let text = [
                    reflection.accomplishments,
                    reflection.difficulties,
                    reflection.feelings,
                    reflection.improvements,
                ].joined(separator: " ").lowercased()
                return entry.terms.contains { text.contains($0) }
            }.count

            // Three separate days before calling something a pattern.
            guard count >= 3 else { return nil }
            return Theme(
                label: entry.label,
                count: count,
                phrasing: "They have mentioned \(entry.phrasing) on \(count) of their last \(reflections.count) reflections."
            )
        }
        .sorted { $0.count > $1.count }
    }

    private static func streak(in reflections: [Reflection], now: Date, calendar: Calendar) -> Int {
        let days = Set(reflections.map { calendar.startOfDay(for: $0.date) })
        var streak = 0
        var cursor = calendar.startOfDay(for: now)

        // Today not being written yet should not break a run built up to yesterday.
        if !days.contains(cursor) {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        while days.contains(cursor) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }
}
