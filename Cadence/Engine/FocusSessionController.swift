#if canImport(ActivityKit)
import ActivityKit
#endif
import Foundation
import SwiftData
import SwiftUI

/// Owns a running focus session independently of any view, so the timer survives closing the
/// timer screen — and keeps counting while you look at something else.
///
/// Countdowns are derived from a wall-clock deadline, never decremented on a tick. A
/// decrementing counter silently freezes whenever iOS suspends the app; a deadline does not.
@Observable
final class FocusSessionController {
    private(set) var task: TaskItem?
    private(set) var plan: FocusPlan?
    private(set) var phaseIndex = 0
    private(set) var isPaused = false
    private(set) var finished = false

    /// When the current phase ends. Nil while paused.
    private var phaseEndsAt: Date?
    /// Seconds left at the moment of pausing.
    private var pausedRemaining: Int?
    /// Focus time banked from phases already completed.
    private var bankedFocusSeconds = 0
    private var phaseStartedAt: Date?
    private var record: FocusSessionRecord?
    #if canImport(ActivityKit)
    /// The Lock Screen / Dynamic Island Activity for this session, if the system granted one.
    /// Nil whenever the user has Live Activities off system-wide — that's a normal, silent
    /// no-op path, not a failure to surface. ActivityKit doesn't exist outside iOS/iPadOS, so
    /// this (and the three methods below that touch it) are absent entirely on other platforms.
    private var activity: Activity<FocusActivityAttributes>?
    #endif

    var isActive: Bool { task != nil && !finished }

    var currentPhase: FocusPhase? {
        guard let plan, plan.phases.indices.contains(phaseIndex) else { return nil }
        return plan.phases[phaseIndex]
    }

    var secondsRemaining: Int {
        if let pausedRemaining { return pausedRemaining }
        guard let phaseEndsAt else { return 0 }
        return max(0, Int(phaseEndsAt.timeIntervalSinceNow.rounded()))
    }

    var focusedSeconds: Int {
        bankedFocusSeconds + currentPhaseFocusSeconds
    }

    var phaseLabel: String {
        guard let plan, let phase = currentPhase else { return "" }
        guard phase.kind == .focus,
              let position = plan.focusPhases.firstIndex(where: { $0.id == phase.id })
        else { return phase.kind.label }
        return "Focus session \(position + 1) of \(plan.focusPhases.count)"
    }

    // MARK: - Lifecycle

    func start(task: TaskItem, plan: FocusPlan, context: ModelContext) {
        let session = FocusSessionRecord(plannedMinutes: plan.focusMinutes, task: task)
        context.insert(session)
        record = session

        task.status = .inProgress
        if task.startedAt == nil { task.startedAt = Date() }
        try? context.save()
        WidgetBridge.refresh(context: context)

        self.task = task
        self.plan = plan
        finished = false
        phaseIndex = 0
        bankedFocusSeconds = 0
        isPaused = false
        beginPhase(at: 0)
        startActivity()
    }

    func pause() {
        guard !isPaused else { return }
        pausedRemaining = secondsRemaining
        bankedFocusSeconds += currentPhaseFocusSeconds
        phaseStartedAt = nil
        phaseEndsAt = nil
        isPaused = true
        cancelPhaseAlerts()
        updateActivity()
    }

    func resume() {
        guard isPaused, let pausedRemaining else { return }
        phaseEndsAt = Date().addingTimeInterval(TimeInterval(pausedRemaining))
        phaseStartedAt = Date()
        self.pausedRemaining = nil
        isPaused = false
        schedulePhaseAlerts()
        updateActivity()
    }

    /// Called on a tick and on returning from the background. Only advances phases; the
    /// countdown itself is derived from the deadline.
    func advanceIfNeeded() {
        guard isActive, !isPaused, let plan else { return }

        var didAdvance = false

        // A loop, not a single step: coming back from the background can land several phases
        // later, and every boundary in between still has to be banked.
        while let deadline = phaseEndsAt, deadline <= Date() {
            bankedFocusSeconds += currentPhaseFocusSeconds

            let next = phaseIndex + 1
            guard next < plan.phases.count else {
                complete()
                return
            }

            phaseIndex = next
            // Chained from the deadline that just passed, not from now, so time spent
            // suspended does not silently stretch the session.
            phaseStartedAt = deadline
            phaseEndsAt = deadline.addingTimeInterval(TimeInterval(plan.phases[next].minutes * 60))
            didAdvance = true
        }

        if didAdvance {
            updateActivity()
        }
    }

    func finishEarly() {
        bankedFocusSeconds += currentPhaseFocusSeconds
        complete()
    }

    /// Called when a task is marked done somewhere other than the timer screen — a checkbox
    /// on the Day tab, for instance. The session has no way to notice that on its own, so
    /// whoever changes the task's status is responsible for telling it. Banks whatever focus
    /// time was tracked so far and clears immediately, rather than leaving `finished` true and
    /// waiting for a visit to the timer screen that may never come.
    func discardIfTracking(_ task: TaskItem, context: ModelContext) {
        guard self.task?.id == task.id, isActive else { return }
        finishEarly()
        commit(context: context)
        clear()
    }

    /// Writes the measured time back and clears the session.
    func commit(context: ModelContext) {
        guard let task else { return }
        record?.endedAt = Date()
        record?.elapsedMinutes = max(1, focusedSeconds / 60)
        record?.completed = finished
        task.actualMinutes = task.focusSessionsList.reduce(0) { $0 + $1.elapsedMinutes }
        try? context.save()
        WidgetBridge.refresh(context: context)
    }

    func clear() {
        cancelPhaseAlerts()
        endActivity()
        task = nil
        plan = nil
        record = nil
        phaseEndsAt = nil
        pausedRemaining = nil
        phaseStartedAt = nil
        bankedFocusSeconds = 0
        phaseIndex = 0
        isPaused = false
        finished = false
    }

    // MARK: - Internals

    private func beginPhase(at index: Int) {
        guard let plan, plan.phases.indices.contains(index) else { return }
        let phase = plan.phases[index]
        phaseStartedAt = Date()
        phaseEndsAt = Date().addingTimeInterval(TimeInterval(phase.minutes * 60))
        pausedRemaining = nil
        schedulePhaseAlerts()
    }

    private func complete() {
        cancelPhaseAlerts()
        endActivity()
        finished = true
        phaseEndsAt = nil
        phaseStartedAt = nil
        pausedRemaining = nil
    }

    // MARK: - Live Activity
    // ActivityKit-only; every method here is a no-op on platforms without it, so call sites
    // elsewhere in this file never need their own platform checks.

    #if canImport(ActivityKit)
    private func currentContentState() -> FocusActivityAttributes.ContentState? {
        guard let plan, let phase = currentPhase else { return nil }
        let position = plan.focusPhases.firstIndex(where: { $0.id == phase.id })
        return FocusActivityAttributes.ContentState(
            phaseLabel: phase.kind.label,
            isBreak: phase.kind.isBreak,
            phaseNumber: (position ?? 0) + 1,
            totalFocusBlocks: plan.focusPhases.count,
            isPaused: isPaused,
            endDate: phaseEndsAt ?? Date(),
            pausedRemainingSeconds: pausedRemaining ?? 0,
            phaseTotalSeconds: max(1, phase.minutes * 60)
        )
    }
    #endif

    private func startActivity() {
        #if canImport(ActivityKit)
        guard ActivityAuthorizationInfo().areActivitiesEnabled, let state = currentContentState() else { return }
        let attributes = FocusActivityAttributes(taskTitle: task?.title ?? "Focus")
        activity = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil))
        #endif
    }

    private func updateActivity() {
        #if canImport(ActivityKit)
        guard let activity, let state = currentContentState() else { return }
        Task { await activity.update(.init(state: state, staleDate: nil)) }
        #endif
    }

    private func endActivity() {
        #if canImport(ActivityKit)
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .default) }
        #endif
    }

    /// Every remaining boundary, queued with the system up front. These are what actually tell
    /// the user a phase ended while the app is not running.
    private func schedulePhaseAlerts() {
        guard let plan, let phaseEndsAt else { return }
        cancelPhaseAlerts()

        var fireAt = phaseEndsAt
        for index in (phaseIndex + 1)..<plan.phases.count {
            let phase = plan.phases[index]
            NotificationService.scheduleFocusAlert(
                index: index,
                at: fireAt,
                title: phase.kind.isBreak ? "Focus block complete" : "Break over",
                body: phase.kind.isBreak
                    ? "Take \(phase.minutes) minutes."
                    : "Back to \(task?.title ?? "your task")."
            )
            fireAt = fireAt.addingTimeInterval(TimeInterval(phase.minutes * 60))
        }

        NotificationService.scheduleFocusAlert(
            index: plan.phases.count,
            at: fireAt,
            title: "Session complete",
            body: "\(task?.title ?? "Your task") — that is the whole plan done."
        )
    }

    private func cancelPhaseAlerts() {
        guard let plan else { return }
        NotificationService.cancelFocusAlerts(count: plan.phases.count + 1)
    }

    private var currentPhaseFocusSeconds: Int {
        guard let phase = currentPhase, phase.kind == .focus, let phaseStartedAt else { return 0 }
        // Clamped to the phase deadline: when this is banked at a boundary the app may have
        // been suspended long past it, and that overshoot is not focused time.
        let cutoff = min(Date(), phaseEndsAt ?? Date())
        return max(0, Int(cutoff.timeIntervalSince(phaseStartedAt).rounded()))
    }
}
