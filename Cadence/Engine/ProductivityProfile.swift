import Foundation

/// Simple aggregates over completed work — plain statistics, not a learned model.
/// There is no useful signal to fit until a real history exists.
struct ProductivityProfile {
    /// Ratio of actual to estimated minutes, per category.
    private var bias: [TaskCategory: Double] = [:]
    private var biasSamples: [TaskCategory: Int] = [:]
    private var hourly: [Int: (finished: Int, total: Int)] = [:]

    /// Below these counts a single unusual day would swing every future estimate.
    private static let minimumBiasSamples = 3
    private static let minimumHourSamples = 4

    static func build(from tasks: [TaskItem], calendar: Calendar = .current) -> ProductivityProfile {
        var profile = ProductivityProfile()
        var ratios: [TaskCategory: [Double]] = [:]

        for task in tasks {
            if task.status == .completed, task.actualMinutes > 0, task.estimatedMinutes > 0 {
                let ratio = Double(task.actualMinutes) / Double(task.estimatedMinutes)
                // Clamp outliers so one abandoned-then-resumed task cannot dominate.
                ratios[task.category, default: []].append(min(max(ratio, 0.25), 4))
            }

            guard let start = task.scheduledStart, task.status != .scheduled else { continue }
            let hour = calendar.component(.hour, from: start)
            var bucket = profile.hourly[hour] ?? (0, 0)
            bucket.total += 1
            if task.status == .completed { bucket.finished += 1 }
            profile.hourly[hour] = bucket
        }

        for (category, values) in ratios where values.count >= minimumBiasSamples {
            profile.bias[category] = values.reduce(0, +) / Double(values.count)
            profile.biasSamples[category] = values.count
        }

        return profile
    }

    func completionRate(forHour hour: Int) -> Double? {
        guard let bucket = hourly[hour], bucket.total >= Self.minimumHourSamples else { return nil }
        return Double(bucket.finished) / Double(bucket.total)
    }

    func estimate(baseMinutes: Int, category: TaskCategory) -> (minutes: Int, isPersonalized: Bool) {
        guard let factor = bias[category] else { return (baseMinutes, false) }
        let adjusted = Int((Double(baseMinutes) * factor / 5).rounded()) * 5
        return (max(5, adjusted), true)
    }

    func biasDescription(for category: TaskCategory) -> String? {
        guard let factor = bias[category], let samples = biasSamples[category] else { return nil }
        let percent = Int(((factor - 1) * 100).rounded())
        guard abs(percent) >= 10 else { return nil }
        let direction = percent > 0 ? "longer" : "shorter"
        return "\(category.label) tasks run about \(abs(percent))% \(direction) than you estimate (\(samples) tasks)."
    }

    var allBiasDescriptions: [String] {
        TaskCategory.allCases.compactMap(biasDescription(for:))
    }

    var bestHours: [Int] {
        hourly
            .filter { $0.value.total >= Self.minimumHourSamples }
            .sorted { Double($0.value.finished) / Double($0.value.total) > Double($1.value.finished) / Double($1.value.total) }
            .prefix(2)
            .map(\.key)
    }
}
