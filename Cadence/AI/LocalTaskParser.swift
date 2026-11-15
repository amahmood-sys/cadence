import Foundation

/// Deterministic natural-language parser. Runs entirely on device and is the sole parser when
/// the AI layer is off or unreachable, so the capture loop never depends on connectivity.
struct LocalTaskParser {
    var calendar: Calendar = .current

    func parse(_ input: String, now: Date = Date()) -> ParsedTask {
        // iOS substitutes curly apostrophes as you type, which would stop every pattern
        // written with a straight one from matching.
        let normalized = input
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        // Not lowercased: every pattern is case-insensitive, and the title is cut from this
        // string, so "Professor Smith" keeps its capitals.
        var scanner = PhraseScanner(normalized)

        let recurrence = scanner.matchRecurrence()
        // Before durations: "in 2 hours" is when to start, not how long.
        let startOffset = scanner.matchRelativeStart()
        let duration = scanner.matchDuration()
        let deadlineToken = scanner.matchDeadline()
        let deadlineTime = scanner.matchDeadlineTime()
        var dayToken = scanner.matchRelativeDay()
        let timeToken = scanner.matchTime()
        let partOfDay = timeToken?.partOfDay ?? scanner.matchPartOfDay()
        let importance = scanner.matchImportance()

        // "gym every monday" starts on the next Monday, not today.
        if dayToken == nil, let recurrence {
            let day = String(recurrence.dropFirst("every ".count))
            if day == "weekend" { dayToken = .weekend }
            else if WeekdayNames.full.contains(day) { dayToken = .weekday(WeekdayNames.index(day), forceNext: false) }
        }

        let title = Titlecase.clean(scanner.titleRemainder, fallback: normalized)
        let category = CategoryClassifier.classify(title: title, original: input)

        let relativeStart = startOffset.map { now.addingTimeInterval(TimeInterval($0 * 60)) }
        let scheduledDay = dayToken.map { resolveDay($0, now: now) }
            ?? relativeStart.map { calendar.startOfDay(for: $0) }
            ?? partOfDay.flatMap { _ in calendar.startOfDay(for: now) }

        var deadline = deadlineToken.map { endOfDay(resolveDay($0, now: now)) }
        if let deadlineTime {
            let base = deadlineToken.map { resolveDay($0, now: now) } ?? scheduledDay ?? calendar.startOfDay(for: now)
            deadline = calendar.date(bySettingHour: deadlineTime.hour, minute: deadlineTime.minute, second: 0, of: base)
            // "by 5pm" said at 6pm means tomorrow's 5pm.
            if deadlineToken == nil, scheduledDay == nil, let passed = deadline, passed <= now {
                deadline = calendar.date(byAdding: .day, value: 1, to: passed)
            }
        }

        var explicitTime = relativeStart
        if let timeToken, var hourMinute = timeToken.hourMinute {
            // "at 8 tonight" is 20:00, whatever the bare-hour rule would pick.
            if timeToken.isBare, hourMinute.hour < 12, [.afternoon, .evening, .night].contains(partOfDay) {
                hourMinute.hour += 12
            }
            let base = scheduledDay ?? calendar.startOfDay(for: now)
            explicitTime = calendar.date(
                bySettingHour: hourMinute.hour,
                minute: hourMinute.minute,
                second: 0,
                of: base
            )
        }

        let estimated = duration?.minutes ?? DurationHeuristic.estimate(title: title, category: category)

        var parsed = ParsedTask(
            title: title,
            scheduledDay: scheduledDay,
            explicitTime: explicitTime,
            partOfDay: partOfDay,
            deadline: deadline,
            durationMinutes: estimated,
            durationWasExplicit: duration != nil,
            importance: importance ?? inferImportance(deadline: deadline, scheduledDay: scheduledDay, now: now),
            category: category,
            confidence: confidence(hasDay: scheduledDay != nil, hasDuration: duration != nil, titleLength: title.count),
            detectedRecurrence: recurrence,
            source: .local
        )

        if duration == nil && DurationHeuristic.isOpenEnded(title: title) {
            parsed.clarification = .init(
                question: "How much time should I plan for?",
                reason: "This one is open-ended, so the estimate below is a guess."
            )
        }

        return parsed
    }

    private func resolveDay(_ token: DayToken, now: Date) -> Date {
        let today = calendar.startOfDay(for: now)
        switch token {
        case .today:
            return today
        case .tomorrow:
            return calendar.date(byAdding: .day, value: 1, to: today) ?? today
        case .dayAfterTomorrow:
            return calendar.date(byAdding: .day, value: 2, to: today) ?? today
        case .inDays(let count):
            return calendar.date(byAdding: .day, value: count, to: today) ?? today
        case .inWeeks(let count):
            return calendar.date(byAdding: .day, value: count * 7, to: today) ?? today
        case .nextWeek:
            return nextWeekday(2, from: today, forceNext: true)
        case .weekend:
            return nextWeekday(7, from: today, forceNext: false)
        case .weekday(let index, let forceNext):
            return nextWeekday(index, from: today, forceNext: forceNext)
        }
    }

    /// `weekday` uses Foundation's 1 = Sunday convention.
    private func nextWeekday(_ weekday: Int, from today: Date, forceNext: Bool) -> Date {
        let current = calendar.component(.weekday, from: today)
        var delta = (weekday - current + 7) % 7
        if delta == 0 && forceNext { delta = 7 }
        return calendar.date(byAdding: .day, value: delta, to: today) ?? today
    }

    private func endOfDay(_ day: Date) -> Date {
        calendar.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? day
    }

    private func inferImportance(deadline: Date?, scheduledDay: Date?, now: Date) -> Importance {
        guard let deadline else { return .normal }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: deadline).day ?? 99
        if days <= 1 { return .high }
        if days <= 3 { return .normal }
        return .normal
    }

    private func confidence(hasDay: Bool, hasDuration: Bool, titleLength: Int) -> Double {
        var score = 0.45
        if hasDay { score += 0.25 }
        if hasDuration { score += 0.15 }
        if titleLength >= 6 { score += 0.1 }
        return min(score, 0.95)
    }
}

// MARK: - Tokens

enum DayToken {
    case today
    case tomorrow
    case dayAfterTomorrow
    case nextWeek
    case weekend
    case inDays(Int)
    case inWeeks(Int)
    case weekday(Int, forceNext: Bool)
}

struct TimeToken {
    var hourMinute: (hour: Int, minute: Int)?
    var partOfDay: PartOfDay?
    /// No am/pm given, so a part of day said alongside may still move it.
    var isBare = false
}

struct DurationToken {
    var minutes: Int
}

// MARK: - Scanner

/// Consumes recognised phrases out of the input so they cannot leak into the task title.
/// Consumed spans are replaced with a non-word sentinel, which keeps `\b` boundaries intact
/// and stops later patterns from matching across a hole.
private struct PhraseScanner {
    private var working: String
    private static let sentinel: Character = "\u{1}"

    init(_ input: String) {
        self.working = input
    }

    /// What is left, with each consumed span still marked, so the title cleaner can tell
    /// connective words left beside a consumed phrase ("gym on ·") from real ones ("check in").
    var titleRemainder: String {
        working
            .replacingOccurrences(of: String(Self.sentinel), with: " \(Titlecase.hole) ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private mutating func consume(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(working.startIndex..., in: working)
        guard let match = regex.firstMatch(in: working, options: [], range: range) else { return nil }

        var groups: [String] = []
        for index in 0..<match.numberOfRanges {
            if let groupRange = Range(match.range(at: index), in: working) {
                groups.append(String(working[groupRange]))
            } else {
                groups.append("")
            }
        }

        if let full = Range(match.range, in: working) {
            let replacement = String(repeating: String(Self.sentinel), count: 1)
            working.replaceSubrange(full, with: replacement)
        }
        return groups
    }

    // MARK: Relative start

    /// Minutes from now.
    mutating func matchRelativeStart() -> Int? {
        if let groups = consume(#"\bin\s+(a|an|one|two|three|four|five|six|half an|a couple of|\d+(?:\.\d+)?)\s*(hours?|hrs?)\b"#) {
            return Int((NumberWords.value(groups[1]) ?? 1) * 60)
        }
        if let groups = consume(#"\bin\s+(a few|five|ten|fifteen|twenty|thirty|forty[- ]five|\d+)\s*(minutes?|mins?)\b"#) {
            return Int(NumberWords.value(groups[1]) ?? 10)
        }
        return nil
    }

    // MARK: Duration

    mutating func matchDuration() -> DurationToken? {
        if let groups = consume(#"\bfor\s+(a|an|one|two|three|four|five|six|half an|a couple of|a couple|\d+(?:\.\d+)?)\s*(hours?|hrs?|h)\b"#) {
            return DurationToken(minutes: Int((NumberWords.value(groups[1]) ?? 1) * 60))
        }
        if let groups = consume(#"\bfor\s+(a|an|one|two|three|four|five|ten|fifteen|twenty|thirty|forty[- ]five|sixty|\d+)\s*(minutes?|mins?)\b"#) {
            return DurationToken(minutes: Int(NumberWords.value(groups[1]) ?? 30))
        }
        if consume(#"\bfor\s+half\s+an\s+hour\b"#) != nil { return DurationToken(minutes: 30) }
        if consume(#"\bhalf\s+an\s+hour\b"#) != nil { return DurationToken(minutes: 30) }
        if let groups = consume(#"\b(\d+(?:\.\d+)?)\s*(hours?|hrs?)\b"#) {
            return DurationToken(minutes: Int((Double(groups[1]) ?? 1) * 60))
        }
        if let groups = consume(#"\b(\d+)\s*(minutes?|mins?)\b"#) {
            return DurationToken(minutes: Int(groups[1]) ?? 30)
        }
        if let groups = consume(#"\b(one|two|three|four|five|six)\s+(hours?)\b"#) {
            return DurationToken(minutes: Int((NumberWords.value(groups[1]) ?? 1) * 60))
        }
        if consume(#"\bfor\s+an\s+hour\b"#) != nil { return DurationToken(minutes: 60) }
        if consume(#"\ban\s+hour\b"#) != nil { return DurationToken(minutes: 60) }
        return nil
    }

    // MARK: Deadline

    mutating func matchDeadline() -> DayToken? {
        for keyword in ["by", "due(?:\\s+on)?", "before"] {
            if let groups = consume(#"\b"# + keyword + #"\s+(today|tonight|tomorrow|tmrw|tmr|tmw|this\s+weekend|next\s+week|end\s+of\s+(?:the\s+)?week|(?:next\s+)?\#(WeekdayNames.pattern))\b"#) {
                return DayToken.from(phrase: groups[1])
            }
        }
        return nil
    }

    /// "by 5pm" is a latest finish, not a start time. Needs am/pm or a colon, so "before
    /// my 2pm meeting" and "by 3 people" are left alone.
    mutating func matchDeadlineTime() -> (hour: Int, minute: Int)? {
        if let groups = consume(#"\b(?:by|before|due(?:\s+at)?)\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b"#) {
            return HourResolver.resolve(hour: groups[1], minute: groups[2], meridiem: groups[3])
        }
        if let groups = consume(#"\b(?:by|before|due(?:\s+at)?)\s+(\d{1,2}):(\d{2})\b"#) {
            return HourResolver.resolve(hour: groups[1], minute: groups[2], meridiem: "")
        }
        return nil
    }

    // MARK: Day

    mutating func matchRelativeDay() -> DayToken? {
        if consume(#"\bthe\s+day\s+after\s+tomorrow\b"#) != nil { return .dayAfterTomorrow }
        if consume(#"\b(tomorrow|tmrw|tmr|tmw)\b"#) != nil { return .tomorrow }
        // "tonight" / "this evening" are left for `matchPartOfDay`, which keeps the time of day.
        if consume(#"\btoday\b"#) != nil { return .today }
        if consume(#"\b(this|next)\s+weekend\b"#) != nil { return .weekend }
        if consume(#"\bnext\s+week\b"#) != nil { return .nextWeek }
        if let groups = consume(#"\bin\s+(a|one|two|three|four|\d+)\s+weeks?\b"#) {
            return .inWeeks(Int(NumberWords.value(groups[1]) ?? 1))
        }
        if let groups = consume(#"\bin\s+(a|one|two|three|four|five|six|seven|\d+)\s+days?\b"#) {
            return .inDays(Int(NumberWords.value(groups[1]) ?? 1))
        }
        if let groups = consume(#"\b(?:next|this|on)\s+(\#(WeekdayNames.pattern))\b"#) {
            return .weekday(WeekdayNames.index(groups[1]), forceNext: groups[0].lowercased().hasPrefix("next"))
        }
        if let groups = consume(#"\b(\#(WeekdayNames.pattern))\b"#) {
            return .weekday(WeekdayNames.index(groups[1]), forceNext: false)
        }
        if consume(#"\bsometime\s+this\s+week\b"#) != nil { return .today }
        return nil
    }

    // MARK: Time

    mutating func matchTime() -> TimeToken? {
        if let groups = consume(#"\bat\s+(\d{1,2}):(\d{2})\s*(am|pm)?\b"#) {
            return TimeToken(hourMinute: HourResolver.resolve(hour: groups[1], minute: groups[2], meridiem: groups[3]),
                             partOfDay: nil, isBare: groups[3].isEmpty)
        }
        if let groups = consume(#"\bat\s+(\d{1,2})\s*(am|pm)?\b"#) {
            return TimeToken(hourMinute: HourResolver.resolve(hour: groups[1], minute: "0", meridiem: groups[2]),
                             partOfDay: nil, isBare: groups[2].isEmpty)
        }
        if let groups = consume(#"\b(\d{1,2}):(\d{2})\s*(am|pm)\b"#) {
            return TimeToken(hourMinute: HourResolver.resolve(hour: groups[1], minute: groups[2], meridiem: groups[3]), partOfDay: nil)
        }
        if let groups = consume(#"\b(\d{1,2})\s*(am|pm)\b"#) {
            return TimeToken(hourMinute: HourResolver.resolve(hour: groups[1], minute: "0", meridiem: groups[2]), partOfDay: nil)
        }
        // "meeting 15:30" — a clock time needs no "at".
        if let groups = consume(#"\b(\d{1,2}):(\d{2})\b"#) {
            return TimeToken(hourMinute: HourResolver.resolve(hour: groups[1], minute: groups[2], meridiem: ""),
                             partOfDay: nil, isBare: true)
        }
        return nil
    }

    mutating func matchPartOfDay() -> PartOfDay? {
        if consume(#"\b(?:in\s+the\s+|this\s+)?morning\b"#) != nil { return .morning }
        if consume(#"\b(?:in\s+the\s+|this\s+)?afternoon\b"#) != nil { return .afternoon }
        if consume(#"\b(?:(?:in\s+the\s+|this\s+)?evening|tonight)\b"#) != nil { return .evening }
        if consume(#"\b(?:at\s+)?night\b"#) != nil { return .night }
        return nil
    }

    // MARK: Importance

    mutating func matchImportance() -> Importance? {
        if consume(#"\b(urgent|asap|critical|top\s+priority)\b"#) != nil { return .critical }
        if consume(#"\b(important|high\s+priority|must)\b"#) != nil { return .high }
        if consume(#"\b(whenever|if\s+i\s+have\s+time|low\s+priority|no\s+rush)\b"#) != nil { return .low }
        return nil
    }

    // MARK: Recurrence

    mutating func matchRecurrence() -> String? {
        if let groups = consume(#"\bevery\s+(day|weekday|weekend|week|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b"#) {
            return "every \(groups[1].lowercased())"
        }
        if consume(#"\bevery\s+other\s+day\b"#) != nil { return "every other day" }
        if consume(#"\bdaily\b"#) != nil { return "daily" }
        if consume(#"\bweekdays\b"#) != nil { return "weekdays" }
        return nil
    }
}

// MARK: - Support

extension DayToken {
    static func from(phrase: String) -> DayToken {
        let normalized = phrase.lowercased().replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        switch normalized {
        case "today", "tonight": return .today
        case "tomorrow", "tmrw", "tmr", "tmw": return .tomorrow
        case "this weekend": return .weekend
        case "next week", "end of week", "end of the week": return .nextWeek
        default:
            let day = normalized.replacingOccurrences(of: "next ", with: "")
            return .weekday(WeekdayNames.index(day), forceNext: normalized.hasPrefix("next"))
        }
    }
}

enum WeekdayNames {
    /// Full names plus the short forms people actually type. No "sat"/"sun": "study for the SAT"
    /// must not become a Saturday task. Longest alternatives first so "thurs" isn't cut to "thu".
    static let full = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    static let pattern = "(?:monday|mon|tuesday|tues|tue|wednesday|weds|wed|thursday|thurs|thur|thu|friday|fri|saturday|sunday)"

    /// Foundation weekday numbering: 1 = Sunday. Keyed on the first two letters so every
    /// spelling `pattern` accepts lands on the right day.
    static func index(_ name: String) -> Int {
        switch name.lowercased().prefix(2) {
        case "su": 1
        case "mo": 2
        case "tu": 3
        case "we": 4
        case "th": 5
        case "fr": 6
        case "sa": 7
        default: 2
        }
    }
}

enum NumberWords {
    static func value(_ token: String) -> Double? {
        let normalized = token.trimmingCharacters(in: .whitespaces).lowercased()
        if let numeric = Double(normalized) { return numeric }
        switch normalized {
        case "a", "an", "one": return 1
        case "half an": return 0.5
        case "a couple", "a couple of", "two": return 2
        case "three": return 3
        case "four": return 4
        case "five": return 5
        case "six": return 6
        case "seven": return 7
        case "ten": return 10
        case "fifteen": return 15
        case "twenty": return 20
        case "thirty": return 30
        case "forty-five", "forty five": return 45
        case "sixty": return 60
        default: return nil
        }
    }
}

enum HourResolver {
    static func resolve(hour: String, minute: String, meridiem: String) -> (hour: Int, minute: Int)? {
        guard var h = Int(hour), (0...23).contains(h) else { return nil }
        let m = Int(minute) ?? 0
        let mer = meridiem.lowercased()

        if mer == "pm" && h < 12 { h += 12 }
        else if mer == "am" && h == 12 { h = 0 }
        else if mer.isEmpty {
            // A bare hour reads as the one a person would actually mean: "at 7" is the evening,
            // "at 9" is the morning. Same rule the on-device model is given.
            if (1...7).contains(h) { h += 12 }
        }
        return (h, min(m, 59))
    }
}

enum Titlecase {
    private static let leadingFiller = [
        "i also need to", "i need to", "i have to", "i want to", "i should",
        "remember to", "remind me to", "make sure to", "dont forget to", "don't forget to",
        "i gotta", "i must", "need to", "have to", "add",
    ]

    /// Marks where the scanner consumed a phrase. Never typed by a person.
    static let hole = "\u{1}"

    static func clean(_ text: String, fallback: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A phrase consumed off the front ("tomorrow I need to…") mustn't hide the filler.
        while result.hasPrefix(hole) { result = String(result.dropFirst()).trimmingCharacters(in: .whitespaces) }

        // Word boundary required: "address envelopes" is not "add" + "ress envelopes".
        for filler in leadingFiller where result.lowercased().hasPrefix(filler + " ") {
            result = String(result.dropFirst(filler.count)).trimmingCharacters(in: .whitespaces)
            break
        }

        // Consuming a phrase leaves its connective tissue behind: "gym on monday" becomes
        // "gym on", "...before my 2pm meeting, it's urgent" becomes "...meeting , it's".
        let danglers: Set<String> = [
            "on", "at", "for", "by", "in", "this", "next", "the", "and", "a", "an", "to",
            "it's", "its", "it", "is", "was", "my", "of", "but", "so", "then", "before", "after",
        ]
        // Only words left right behind a consumed phrase go: "check in" and "hand essay in" keep theirs.
        var besideHole = false
        while true {
            result = result
                .replacingOccurrences(of: "\\s+([,;.])", with: "$1", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))
            guard let last = result.split(separator: " ").last else { break }
            if String(last) == hole {
                besideHole = true
            } else if !besideHole || !danglers.contains(
                String(last).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.;:"))) {
                break
            }
            result = result.split(separator: " ").dropLast().joined(separator: " ")
        }
        result = result
            .replacingOccurrences(of: hole, with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+([,;.])", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))

        if result.isEmpty {
            result = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result.prefix(1).uppercased() + result.dropFirst()
    }
}

enum CategoryClassifier {
    private static let keywords: [(TaskCategory, [String])] = [
        (.study, ["study", "homework", "assignment", "revise", "exam", "read", "lecture", "essay", "problem set", "econ", "statistics", "math", "class", "course", "notes"]),
        (.fitness, ["gym", "run", "workout", "exercise", "lift", "yoga", "swim", "walk", "train"]),
        (.creative, ["app", "code", "build", "design", "write", "draft", "portfolio", "project", "prototype", "ship", "refactor", "debug"]),
        (.admin, ["email", "invoice", "form", "submit", "apply", "application", "resume", "cv", "taxes", "paperwork", "book", "schedule"]),
        (.work, ["meeting", "client", "report", "deck", "presentation", "standup", "review", "shift"]),
        (.errand, ["buy", "groceries", "shop", "pick up", "drop off", "return", "clean", "laundry"]),
        (.personal, ["call", "text", "mom", "dad", "friend", "family", "dinner", "birthday"]),
    ]

    static func classify(title: String, original: String) -> TaskCategory {
        let haystack = (title + " " + original).lowercased()
        var best: (category: TaskCategory, hits: Int)?
        for (category, terms) in keywords {
            let hits = terms.filter { haystack.contains($0) }.count
            if hits > 0 && hits > (best?.hits ?? 0) {
                best = (category, hits)
            }
        }
        return best?.category ?? .personal
    }
}

enum DurationHeuristic {
    private static let byCategory: [TaskCategory: Int] = [
        .study: 60,
        .work: 60,
        .creative: 90,
        .admin: 30,
        .fitness: 60,
        .personal: 30,
        .errand: 45,
    ]

    private static let longSignals = ["build", "make", "write", "design", "develop", "create", "finish", "complete", "prepare"]
    private static let shortSignals = ["call", "email", "text", "book", "submit", "send", "check", "reply", "pick up"]

    static func estimate(title: String, category: TaskCategory) -> Int {
        let lowered = title.lowercased()
        var minutes = byCategory[category] ?? 45

        if shortSignals.contains(where: { lowered.contains($0) }) {
            minutes = min(minutes, 20)
        } else if longSignals.contains(where: { lowered.contains($0) }) {
            minutes = max(minutes, 90)
        }

        if let pages = pageCount(in: lowered) {
            minutes = max(15, Int(Double(pages) * 1.8))
        }

        return round(minutes)
    }

    /// True when the phrasing gives no signal about scope. Any estimate here is a guess,
    /// and the user should see that instead of it being quietly committed to.
    static func isOpenEnded(title: String) -> Bool {
        let lowered = title.lowercased()
        let vague = ["work on", "look at", "start", "continue", "make progress", "spend time"]
        return vague.contains { lowered.contains($0) }
    }

    private static func pageCount(in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*pages?"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return Int(text[range])
    }

    private static func round(_ minutes: Int) -> Int {
        let step = 15
        return max(step, Int((Double(minutes) / Double(step)).rounded()) * step)
    }
}
