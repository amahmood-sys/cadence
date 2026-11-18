import Foundation

struct BusyInterval: Identifiable, Hashable {
    let id = UUID()
    let start: Date
    let end: Date
    let title: String
    let isCalendarEvent: Bool
    /// Stable across refreshes (unlike `id`), so a calendar event can be remembered as done or hidden.
    var key: String? = nil

    func overlaps(_ other: BusyInterval) -> Bool { start < other.end && other.start < end }
    func overlaps(start otherStart: Date, end otherEnd: Date) -> Bool {
        start < otherEnd && otherStart < end
    }
}

struct ScheduleCandidate: Identifiable, Hashable {
    let id = UUID()
    let start: Date
    let end: Date
    let score: Double
    let reasons: [String]
    let dayShift: Int

    var range: String { Format.range(start, end) }
}

struct SchedulingInputs {
    var durationMinutes: Int
    var preferredDay: Date?
    var explicitTime: Date?
    var partOfDay: PartOfDay?
    var deadline: Date?
    var importance: Importance
}

/// Deterministic slot finder. The AI never picks times — it supplies duration and intent,
/// and this decides what actually fits around the calendar and the rest of the day.
struct SchedulingEngine {
    var calendar: Calendar = .current
    var workdayStartMinutes: Int
    var workdayEndMinutes: Int
    var minimumBreakMinutes: Int
    var productivity: ProductivityProfile

    /// Slots begin on quarter hours so proposals read like something a person would write down.
    private let granularityMinutes = 15
    /// Never propose a start that is already upon the user.
    private let leadTimeMinutes = 10
    private let maxDaysToSearch = 7

    func candidates(for inputs: SchedulingInputs, busy: [BusyInterval], now: Date = Date(), limit: Int = 3) -> [ScheduleCandidate] {
        let targetDay = calendar.startOfDay(for: inputs.preferredDay ?? now)
        var found: [ScheduleCandidate] = []

        for dayShift in 0..<maxDaysToSearch {
            guard let day = calendar.date(byAdding: .day, value: dayShift, to: targetDay) else { break }
            if let deadline = inputs.deadline, day > calendar.startOfDay(for: deadline) { break }

            let slots = slots(on: day, inputs: inputs, busy: busy, now: now, dayShift: dayShift)
            found.append(contentsOf: slots)
            if found.count >= limit && dayShift > 0 { break }
            if !slots.isEmpty && dayShift == 0 && slots.count >= limit { break }
        }

        return Array(found.sorted { $0.score > $1.score }.prefix(limit))
    }

    /// New homes for several tasks at once, most important first. Each pick is booked before
    /// the next search, so two tasks are never offered the same opening. A task with no room in
    /// the next week is left out rather than forced somewhere.
    func rehome(_ items: [(id: UUID, inputs: SchedulingInputs)], busy: [BusyInterval], now: Date = Date()) -> [UUID: ScheduleCandidate] {
        var booked = busy
        var result: [UUID: ScheduleCandidate] = [:]
        for item in items.sorted(by: { $0.inputs.importance > $1.inputs.importance }) {
            guard let best = candidates(for: item.inputs, busy: booked, now: now, limit: 1).first else { continue }
            result[item.id] = best
            booked.append(BusyInterval(start: best.start, end: best.end, title: "", isCalendarEvent: false))
        }
        return result
    }

    private func slots(on day: Date, inputs: SchedulingInputs, busy: [BusyInterval], now: Date, dayShift: Int) -> [ScheduleCandidate] {
        guard let windowStart = calendar.date(bySettingHour: workdayStartMinutes / 60, minute: workdayStartMinutes % 60, second: 0, of: day),
              let windowEnd = calendar.date(bySettingHour: workdayEndMinutes / 60, minute: workdayEndMinutes % 60, second: 0, of: day)
        else { return [] }

        let duration = TimeInterval(inputs.durationMinutes * 60)
        var results: [ScheduleCandidate] = []

        // A time the person typed is offered as itself, even outside working hours — working
        // hours shape suggestions, they don't overrule "gym at 6am".
        if let explicit = inputs.explicitTime, calendar.isDate(explicit, inSameDayAs: day), explicit > now,
           inputs.deadline.map({ explicit.addingTimeInterval(duration) <= $0 }) ?? true,
           !busy.contains(where: { $0.overlaps(start: explicit, end: explicit.addingTimeInterval(duration)) }) {
            results.append(score(start: explicit, end: explicit.addingTimeInterval(duration), inputs: inputs,
                                 busy: busy, dayShift: dayShift))
        }

        let earliest = max(windowStart, roundUp(now.addingTimeInterval(TimeInterval(leadTimeMinutes * 60))))
        guard earliest < windowEnd else { return results }

        let relevantBusy = busy.filter { $0.end > earliest && $0.start < windowEnd }
        var cursor = roundUp(earliest)

        while cursor.addingTimeInterval(duration) <= windowEnd {
            let slotEnd = cursor.addingTimeInterval(duration)
            // "by 5pm": nothing that finishes after it.
            if let deadline = inputs.deadline, slotEnd > deadline { break }
            if results.contains(where: { $0.start == cursor }) {
                cursor = cursor.addingTimeInterval(TimeInterval(granularityMinutes * 60))
                continue
            }
            let conflict = relevantBusy.first { $0.overlaps(start: cursor, end: slotEnd) }

            if let conflict {
                cursor = roundUp(conflict.end)
                continue
            }

            let scored = score(start: cursor, end: slotEnd, inputs: inputs, busy: relevantBusy, dayShift: dayShift)
            results.append(scored)
            cursor = cursor.addingTimeInterval(TimeInterval(granularityMinutes * 60))
        }

        // Keep the best few per day so a long empty afternoon does not crowd out other days.
        return Array(results.sorted { $0.score > $1.score }.prefix(3))
    }

    private func score(start: Date, end: Date, inputs: SchedulingInputs, busy: [BusyInterval], dayShift: Int) -> ScheduleCandidate {
        var score = 100.0
        var reasons: [String] = []

        let minutesFromMidnight = calendar.component(.hour, from: start) * 60 + calendar.component(.minute, from: start)

        if let explicit = inputs.explicitTime {
            let requested = calendar.component(.hour, from: explicit) * 60 + calendar.component(.minute, from: explicit)
            let drift = abs(minutesFromMidnight - requested)
            if drift == 0 {
                score += 120
                reasons.append("At the time you asked for")
            } else {
                score += max(0, 100 - Double(drift))
                if drift <= 60 { reasons.append("Closest opening to \(Format.clock(explicit))") }
            }
        }

        if let part = inputs.partOfDay {
            let window = part.window
            if (window.start...window.end).contains(minutesFromMidnight) {
                score += 45
                reasons.append("\(part.label) as requested")
            } else {
                score -= 30
            }
        }

        let hour = calendar.component(.hour, from: start)
        let hourScore = productivity.completionRate(forHour: hour)
        if let hourScore {
            score += (hourScore - 0.5) * 60
            if hourScore >= 0.75 {
                reasons.append("You finish most work scheduled around this hour")
            }
        }

        // Earlier is better, more so as the task matters more or the deadline nears.
        score -= Double(dayShift) * 25
        score -= Double(minutesFromMidnight) / 60 * Double(inputs.importance.rawValue)

        if inputs.importance >= .high, minutesFromMidnight < 12 * 60 {
            score += 20
            reasons.append("Earlier slot for a high-priority task")
        }

        if let deadline = inputs.deadline {
            let hoursToSpare = deadline.timeIntervalSince(end) / 3600
            if hoursToSpare < 24 {
                score += 35
                reasons.append("Leaves room before the deadline")
            }
        }

        if let gap = gapBefore(start: start, busy: busy), gap < Double(minimumBreakMinutes) * 60 {
            score -= 25
        } else if !busy.isEmpty {
            reasons.append("Has a break either side")
        }

        if dayShift > 0 {
            reasons.append("Today is full — this is the next opening")
        }

        return ScheduleCandidate(start: start, end: end, score: score, reasons: Array(reasons.prefix(2)), dayShift: dayShift)
    }

    private func gapBefore(start: Date, busy: [BusyInterval]) -> TimeInterval? {
        busy.filter { $0.end <= start }.map { start.timeIntervalSince($0.end) }.min()
    }

    private func roundUp(_ date: Date) -> Date {
        let minute = calendar.component(.minute, from: date)
        let remainder = minute % granularityMinutes
        let bump = remainder == 0 ? 0 : granularityMinutes - remainder
        // Truncates to the minute; `date(bySetting: .second…)` rounds forward to the next one.
        let stripped = calendar.dateInterval(of: .minute, for: date)?.start ?? date
        return calendar.date(byAdding: .minute, value: bump, to: stripped) ?? date
    }
}
