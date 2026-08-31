import Foundation
import FoundationModels

struct DaySummary {
    var planned: Int
    var completed: Int
    var skipped: Int
    var estimatedMinutes: Int
    var actualMinutes: Int
    var completedByCategory: [String: Int]
    var morningCompletionRate: Double?
    var afternoonCompletionRate: Double?
    var focusedMinutes: Int

    /// A neutral description of the day, written on device.
    ///
    /// Deliberately not a scoreboard. "You completed 0 of 0 planned tasks" is technically true
    /// and useless — it reads as a verdict on a day that simply was not planned in the app.
    /// Every branch here says what happened without implying the user fell short.
    var snapshot: String {
        if planned == 0 {
            return focusedMinutes > 0
                ? "Today was more open-ended, without planned tasks recorded. You did put in \(Format.duration(minutes: focusedMinutes)) of focused time, so there was still movement even though it was not captured as a schedule."
                : "Today was a more open-ended day — nothing was scheduled in Cadence, so there is not much here to measure against. That is completely fine."
        }

        if completed == planned {
            return "You worked through everything you planned today — all \(planned) \(planned == 1 ? "task" : "tasks")."
        }

        if completed == 0 {
            return "You had \(planned) \(planned == 1 ? "task" : "tasks") scheduled today and the plan did not end up happening. Days go that way sometimes, and it still tells us something useful about the plan itself."
        }

        return "You moved \(completed) of your \(planned) planned tasks forward today."
    }

    /// Always present, never invented. Falls back to the fact that they showed up to reflect —
    /// honest, even when there is nothing more flattering to say.
    var wentWell: String {
        if completed > 0, completed == planned {
            return "You stayed with the plan the whole way through, which is a good sign the day was scoped realistically."
        }

        if completed > 0 {
            if let top = completedByCategory.sorted(by: { $0.value > $1.value }).first, top.value > 1 {
                return "You got \(completed) \(completed == 1 ? "task" : "tasks") done, including several in \(top.key.lowercased())."
            }
            return "You got \(completed) \(completed == 1 ? "task" : "tasks") done and kept the day moving."
        }

        if focusedMinutes > 0 {
            return "You spent \(Format.duration(minutes: focusedMinutes)) in focus sessions, so real work happened even if it did not line up with the schedule."
        }

        return "You took a moment to reflect on the day, which is what gives us something to work with tomorrow."
    }

    /// Measurements worth stating outright. Kept factual and free of judgement so the model can
    /// build on them directly, without first having to walk anything back.
    var measurements: [String] {
        var out: [String] = []

        if planned > 0 {
            out.append("Completed \(completed) of \(planned) planned tasks.")
        }
        if skipped > 0 {
            out.append("\(skipped) \(skipped == 1 ? "task was" : "tasks were") skipped.")
        }
        if actualMinutes > 0, estimatedMinutes > 0 {
            let delta = Int(((Double(actualMinutes) / Double(estimatedMinutes) - 1) * 100).rounded())
            if abs(delta) >= 10 {
                out.append("Tracked work ran \(abs(delta))% \(delta > 0 ? "longer" : "shorter") than estimated.")
            } else {
                out.append("Tracked work landed close to the estimates.")
            }
        }
        if let morning = morningCompletionRate, let afternoon = afternoonCompletionRate {
            out.append("Morning completion \(Int((morning * 100).rounded()))%, afternoon \(Int((afternoon * 100).rounded()))%.")
        }
        return out
    }

    /// True when the day is too thin to support any real conclusion. Used to stop the local
    /// path — and the model — from manufacturing a lesson out of nothing.
    var isThin: Bool {
        planned <= 1 && completed == 0 && focusedMinutes == 0
    }

    static func build(from tasks: [TaskItem], on day: Date, calendar: Calendar = .current) -> DaySummary {
        let dayTasks = tasks.filter { task in
            guard let start = task.scheduledStart else { return false }
            return calendar.isDate(start, inSameDayAs: day) && task.status != .cancelled
        }

        let completed = dayTasks.filter { $0.status == .completed }
        var byCategory: [String: Int] = [:]
        for task in completed {
            byCategory[task.category.label, default: 0] += 1
        }

        let focused = tasks
            .flatMap(\.focusSessionsList)
            .filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
            .reduce(0) { $0 + $1.elapsedMinutes }

        func rate(in hours: Range<Int>) -> Double? {
            let bucket = dayTasks.filter {
                guard let start = $0.scheduledStart else { return false }
                return hours.contains(calendar.component(.hour, from: start))
            }
            guard bucket.count >= 2 else { return nil }
            return Double(bucket.filter { $0.status == .completed }.count) / Double(bucket.count)
        }

        return DaySummary(
            planned: dayTasks.count,
            completed: completed.count,
            skipped: dayTasks.filter { $0.status == .skipped }.count,
            estimatedMinutes: completed.reduce(0) { $0 + ($1.estimate ?? 0) },
            actualMinutes: completed.reduce(0) { $0 + $1.actualMinutes },
            completedByCategory: byCategory,
            morningCompletionRate: rate(in: 0..<12),
            afternoonCompletionRate: rate(in: 12..<24),
            focusedMinutes: focused
        )
    }
}

/// Produces the reflection read-back. The factual half is computed on device and handed to the
/// model as ground truth; the model supplies interpretation and a next step.
struct ReflectionAnalyzer {
    var client: AIClient?
    /// The "Use the AI layer" switch in Settings — a master off switch over both tiers, not just
    /// the DeepSeek one. Defaults true so existing call sites keep their current behavior.
    var aiEnabled: Bool = true

    struct Result {
        var snapshot: String
        var wentWell: String
        var learned: String
        var tomorrow: String
        var wasLocal: Bool
        var failure: String?
    }

    /// - Parameter derivedTrends: statements computed on device from the archive. Past journal
    ///   text is deliberately not a parameter here — it cannot be sent because it is never passed in.
    func analyze(
        reflection: Reflection,
        summary: DaySummary,
        derivedTrends: [String]
    ) async -> Result {
        let local = Result(
            snapshot: summary.snapshot,
            wentWell: summary.wentWell,
            learned: localLearned(summary: summary, trends: derivedTrends),
            tomorrow: localTomorrow(summary: summary),
            wasLocal: true
        )

        if aiEnabled, OnDeviceModel.isAvailable {
            do {
                let response = try await OnDeviceModel.respond(
                    instructions: Self.systemPrompt,
                    prompt: Self.userPrompt(reflection: reflection, summary: summary, derivedTrends: derivedTrends),
                    as: OnDeviceReflectionResponse.self
                )
                return merge(response, local: local)
            } catch {
                // Falls through to the DeepSeek tier rather than giving up on-device unavailability.
            }
        }

        guard let client else { return local }

        do {
            let response = try await client.structured(
                system: Self.systemPrompt,
                user: Self.userPrompt(reflection: reflection, summary: summary, derivedTrends: derivedTrends),
                schema: Self.schema,
                maxTokens: 900,
                as: Response.self
            )
            return merge(response, local: local)
        } catch {
            var failed = local
            failed.failure = (error as? AIError)?.errorDescription ?? error.localizedDescription
            return failed
        }
    }

    /// Both AI tiers return this shape, so a blank field falls back to the on-device text the
    /// same way regardless of which model answered.
    private func merge(_ response: some ReflectionFields, local: Result) -> Result {
        Result(
            snapshot: response.snapshot.isEmpty ? local.snapshot : response.snapshot,
            wentWell: response.wentWell.isEmpty ? local.wentWell : response.wentWell,
            learned: response.learned.isEmpty ? local.learned : response.learned,
            tomorrow: response.tomorrow.isEmpty ? local.tomorrow : response.tomorrow,
            wasLocal: false
        )
    }

    // MARK: - On-device fallback

    private func localLearned(summary: DaySummary, trends: [String]) -> String {
        // A thin day gets honest uncertainty here, not an invented lesson.
        if summary.isThin {
            return "There is not enough here yet to draw a pattern from, and that is fine. A few more days of reflections will give a clearer picture."
        }
        if let trend = trends.first {
            return trend
        }
        if summary.planned > 0, summary.completed < summary.planned {
            return "The plan may have been a little fuller than the day had room for."
        }
        return "Nothing stands out as a pattern yet — a few more days will make the trends clearer."
    }

    private func localTomorrow(summary: DaySummary) -> String {
        if summary.planned == 0 {
            return "Keep it simple: pick one thing you would be glad to have done, give it a realistic block of time, and let that be the win."
        }
        if summary.completed == summary.planned {
            return "Nothing needs changing. Carry the same shape into tomorrow and see if it holds."
        }
        return "Try one or two fewer commitments tomorrow, and make the first one specific enough that starting is easy."
    }

    // MARK: - Prompt

    private static let systemPrompt = """
    You are a constructive personal productivity coach. Your purpose is to help the user \
    understand their day and improve gradually over time. Always communicate in a positive, \
    encouraging, and non-judgemental manner. Never shame, criticise, scold, guilt, or demean \
    the user regardless of their productivity.

    Be honest about the user's actual data. Never fabricate accomplishments or positive \
    outcomes that did not happen. Instead, frame difficult or unproductive days as useful \
    information and opportunities to reset.

    Always distinguish facts from interpretations. Do not infer psychological traits or \
    behavioural patterns without sufficient evidence. When there is insufficient data, say \
    plainly that there is not enough information yet rather than inventing an insight.

    Focus on progress rather than perfection. A missed task is information, not a failure. An \
    unproductive day is information, not a failure. When identifying something that could be \
    improved, frame it immediately as a practical opportunity rather than a criticism.

    End with an encouraging, realistic next step. Prefer one or two high-value actions over a \
    long list of recommendations. The user's goal is continuous improvement in their habits \
    over time, not maximising productivity every single day.

    Never use language implying the user is lazy, undisciplined, failing, wasting time, or not \
    trying hard enough. Never write "you failed to", "you didn't", "you should have", "you \
    only", "unfortunately", "the problem is", or "your journal lacks". Do not open a sentence \
    by pointing out an absence.

    You are given today's entry plus trend statements already computed on the user's device. \
    You do not receive their earlier entries, so never speculate about what they wrote before — \
    work from the trend statements when referring to the past.

    Write four short sections, each a plain paragraph of one to three sentences, addressed to \
    the user as "you":

    snapshot — a neutral description of what actually happened today. Do not open it with a \
    bare completion ratio. On a strong day the numbers can carry the sentence ("you worked \
    through five of your six tasks"); on a quiet one, describe the shape of the day instead \
    ("today was more open-ended than planned") rather than leading with a score of zero.
    went_well — something real that went well. On a thin day this may simply be that they took \
    the time to reflect. Never invent an accomplishment.
    learned — what today suggests. If the evidence is thin, say there is not enough yet.
    tomorrow — one or two small, concrete, achievable next steps. Never a list of corrections.

    The user should finish reading feeling they understand their day better and have a clear, \
    achievable next step.
    """

    private static func userPrompt(
        reflection: Reflection,
        summary: DaySummary,
        derivedTrends: [String]
    ) -> String {
        var sections: [String] = []

        var measured = summary.measurements
        if summary.focusedMinutes > 0 {
            measured.append("\(summary.focusedMinutes) minutes spent in focus sessions.")
        }
        sections.append(
            measured.isEmpty
                ? "Measured today: nothing was scheduled in the app today."
                : "Measured today:\n" + measured.map { "- \($0)" }.joined(separator: "\n")
        )

        if summary.isThin {
            sections.append("Note: today is thin on data. Do not manufacture a pattern from it.")
        }

        if !derivedTrends.isEmpty {
            sections.append(
                "Patterns measured on their device across earlier days (the entries themselves "
                + "are private and not included):\n"
                + derivedTrends.map { "- \($0)" }.joined(separator: "\n")
            )
        }

        var journal: [String] = []
        if !reflection.accomplishments.isEmpty { journal.append("Accomplished: \(reflection.accomplishments)") }
        if !reflection.difficulties.isEmpty { journal.append("Went wrong: \(reflection.difficulties)") }
        if !reflection.feelings.isEmpty { journal.append("Felt: \(reflection.feelings)") }
        if !reflection.improvements.isEmpty { journal.append("Would change: \(reflection.improvements)") }
        sections.append(
            journal.isEmpty
                ? "They wrote very little today. Treat that as fine, not as a shortcoming."
                : "Their words today:\n" + journal.joined(separator: "\n")
        )

        return sections.joined(separator: "\n\n")
    }

    private static let schema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["snapshot", "went_well", "learned", "tomorrow"],
        "properties": [
            "snapshot": ["type": "string", "description": "Neutral description of what happened today."],
            "went_well": ["type": "string", "description": "Something real that went well. Never invented."],
            "learned": ["type": "string", "description": "What today suggests, or an honest statement that there is not enough data yet."],
            "tomorrow": ["type": "string", "description": "One or two small, concrete next steps."],
        ],
    ]

    private struct Response: Decodable, ReflectionFields {
        let snapshot: String
        let wentWell: String
        let learned: String
        let tomorrow: String

        enum CodingKeys: String, CodingKey {
            case snapshot, learned, tomorrow
            case wentWell = "went_well"
        }
    }
}

private protocol ReflectionFields {
    var snapshot: String { get }
    var wentWell: String { get }
    var learned: String { get }
    var tomorrow: String { get }
}

@Generable
private struct OnDeviceReflectionResponse: ReflectionFields {
    @Guide(description: "Neutral description of what happened today.")
    var snapshot: String
    @Guide(description: "Something real that went well. Never invented.")
    var wentWell: String
    @Guide(description: "What today suggests, or an honest statement that there is not enough data yet.")
    var learned: String
    @Guide(description: "One or two small, concrete next steps.")
    var tomorrow: String
}
