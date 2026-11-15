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

    // Focus Recording. `recorder` is nil for an ordinary session.
    private(set) var recordingState: FocusRecordingState = .idle
    private(set) var recorder: FocusRecorder?
    private(set) var strictMode = false
    /// Finished work-block clips, in order. Files live until deleted, saved, or swept after 24h.
    private(set) var clips: [URL] = []
    private(set) var countdownEndsAt: Date?
    /// One line saying why a session that asked to record is running as a plain timer.
    private(set) var recordingNote: String?
    /// What ended a broken session, phrased as a plain fact.
    private(set) var breakReason: String?
    private var appIsActive = true
    private var savedBrightness: CGFloat?
    /// Bumped on every start and clear, so a clip that finishes writing after its session is
    /// gone doesn't land in the next one.
    private var recordingGeneration = 0

    static let countdownSeconds = 3
    static let dimmedBrightness: CGFloat = 0.1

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

    /// Pass a configured `recorder` (camera permission already granted) to record the work
    /// blocks; pass `recordingNote` instead when recording was asked for but isn't possible.
    func start(task: TaskItem, plan: FocusPlan, context: ModelContext,
               recorder: FocusRecorder? = nil, strictMode: Bool = false, recordingNote: String? = nil) {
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
        recordingGeneration += 1
        clips = []
        breakReason = nil
        self.recordingNote = recordingNote
        self.strictMode = strictMode
        self.recorder = recorder
        recorder?.onInterrupted = { [weak self] in self?.send(.cameraInterrupted) }
        recordingState = .idle
        if recorder != nil { send(.start) }
        // The first block's clock starts when the countdown ends, not under it.
        beginPhase(at: 0, delay: recorder == nil ? 0 : Self.countdownSeconds)
        startActivity()
        persist()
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
        persist()
    }

    func resume() {
        guard isPaused, let pausedRemaining else { return }
        phaseEndsAt = Date().addingTimeInterval(TimeInterval(pausedRemaining))
        phaseStartedAt = Date()
        self.pausedRemaining = nil
        isPaused = false
        schedulePhaseAlerts()
        updateActivity()
        persist()
    }

    /// Called on a tick and on returning from the background. Only advances phases; the
    /// countdown itself is derived from the deadline.
    func advanceIfNeeded() {
        guard isActive, !isPaused, let plan else { return }

        if recordingState == .countdown, let countdownEndsAt, countdownEndsAt <= Date() {
            send(.countdownFinished)
        }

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
            if plan.phases[next].kind.isBreak { send(.blockEnded) }
        }

        resumeRecordingIfDue()

        if didAdvance {
            updateActivity()
            persist()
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
        record?.completed = finished && recordingState != .broken
        task.actualMinutes = task.focusSessionsList.reduce(0) { $0 + $1.elapsedMinutes }
        try? context.save()
        WidgetBridge.refresh(context: context)
    }

    func clear() {
        send(.reset)
        recorder = nil
        recordingGeneration += 1
        clips = []
        recordingNote = nil
        breakReason = nil
        strictMode = false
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
        persist()
    }

    // MARK: - Internals

    private func beginPhase(at index: Int, delay: Int = 0) {
        guard let plan, plan.phases.indices.contains(index) else { return }
        let phase = plan.phases[index]
        let start = Date().addingTimeInterval(TimeInterval(delay))
        phaseStartedAt = start
        phaseEndsAt = start.addingTimeInterval(TimeInterval(phase.minutes * 60))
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
        send(.timerFinished)
        persist()
    }

    // MARK: - Surviving termination

    /// iOS often ends a backgrounded app during a 25–50 minute session. Everything needed to
    /// carry on is derived from wall-clock dates, so a small saved copy is enough to pick up
    /// exactly where it was — or, if the plan ran out meanwhile, at its finished screen.
    private struct Saved: Codable {
        struct Phase: Codable { var kind: FocusPhaseKind; var minutes: Int }
        var taskID: UUID
        var recordID: UUID?
        var phases: [Phase]
        var structureName: String
        var phaseIndex: Int
        var isPaused: Bool
        var finished: Bool
        var phaseEndsAt: Date?
        var phaseStartedAt: Date?
        var pausedRemaining: Int?
        var bankedFocusSeconds: Int
        var broken: Bool
        var breakReason: String?
    }

    private static let savedKey = "cadence.focus.session"

    private func persist() {
        guard let task, let plan else {
            UserDefaults.standard.removeObject(forKey: Self.savedKey)
            return
        }
        let saved = Saved(
            taskID: task.id, recordID: record?.id,
            phases: plan.phases.map { .init(kind: $0.kind, minutes: $0.minutes) },
            structureName: plan.structureName, phaseIndex: phaseIndex, isPaused: isPaused,
            finished: finished, phaseEndsAt: phaseEndsAt, phaseStartedAt: phaseStartedAt,
            pausedRemaining: pausedRemaining, bankedFocusSeconds: bankedFocusSeconds,
            broken: recordingState == .broken, breakReason: breakReason
        )
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.savedKey)
    }

    /// Called once at launch, before orphaned Activities and alerts are cleaned up.
    func restore(context: ModelContext) {
        guard task == nil, let data = UserDefaults.standard.data(forKey: Self.savedKey),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        let taskID = saved.taskID
        guard let task = try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == taskID })).first,
              task.status.isOpen
        else {
            UserDefaults.standard.removeObject(forKey: Self.savedKey)
            return
        }
        if let recordID = saved.recordID {
            record = try? context.fetch(FetchDescriptor<FocusSessionRecord>(predicate: #Predicate { $0.id == recordID })).first
        }
        self.task = task
        plan = FocusPlan(phases: saved.phases.map { FocusPhase(kind: $0.kind, minutes: $0.minutes) },
                         structureName: saved.structureName)
        phaseIndex = saved.phaseIndex
        isPaused = saved.isPaused
        finished = saved.finished
        phaseEndsAt = saved.phaseEndsAt
        phaseStartedAt = saved.phaseStartedAt
        pausedRemaining = saved.pausedRemaining
        bankedFocusSeconds = saved.bankedFocusSeconds
        breakReason = saved.breakReason
        // A recording can't outlive the app: leaving it already broke the session, and only
        // that verdict needs carrying over. The camera itself never comes back.
        if saved.broken { recordingState = .broken }
        guard !finished else { return }
        Self.endOrphanedActivities()
        schedulePhaseAlerts()
        startActivity()
        advanceIfNeeded()
    }

    // MARK: - Focus Recording

    /// Called by the root view on every scene-phase change. Leaving the foreground breaks a
    /// recording; coming back may start the next block's recording.
    func sceneChanged(active: Bool) {
        appIsActive = active
        if active {
            advanceIfNeeded()
        } else {
            send(.leftForeground)
        }
    }

    func holdToEnd() {
        send(.holdCompleted)
        finishEarly()
    }

    func strictTouch() {
        send(.strictTouch)
    }

    func deleteClip(_ url: URL) {
        FocusRecorder.delete(url)
        clips.removeAll { $0 == url }
    }

    /// A break ending while the app is in the background waits for the person to come back —
    /// a camera can't start behind the lock screen, and doing so would only break the session.
    private func resumeRecordingIfDue() {
        guard recordingState == .onBreak, appIsActive, currentPhase?.kind == .focus else { return }
        send(.breakEnded)
    }

    /// The only place `recordingState` changes after `start`, and the only place its side
    /// effects happen.
    private func send(_ event: FocusRecordingState.Event) {
        let old = recordingState
        let new = old.next(event)
        guard new != old else { return }
        recordingState = new

        switch new {
        case .countdown:
            countdownEndsAt = Date().addingTimeInterval(TimeInterval(Self.countdownSeconds))
        case .recording:
            countdownEndsAt = nil
            recorder?.startBlock()
            setDimmed(true)
        case .onBreak:
            setDimmed(false)
            keepClip()
        case .completed:
            setDimmed(false)
            countdownEndsAt = nil
            if old == .recording { keepClip() } else { recorder?.discardBlock() }
        case .broken:
            setDimmed(false)
            countdownEndsAt = nil
            recorder?.discardBlock()
            breakReason = switch event {
            case .cameraInterrupted: "The camera was interrupted."
            case .strictTouch: "The screen was touched in Strict mode."
            default: "Cadence left the screen."
            }
            bankedFocusSeconds += currentPhaseFocusSeconds
            complete()
        case .idle:
            setDimmed(false)
            countdownEndsAt = nil
            recorder?.discardBlock()
        }
        updateActivity()
    }

    private func keepClip() {
        guard let recorder else { return }
        let generation = recordingGeneration
        Task { @MainActor in
            guard let url = await recorder.finishBlock() else { return }
            if generation == self.recordingGeneration {
                self.clips.append(url)
            } else {
                FocusRecorder.delete(url)
            }
        }
    }

    /// Dim and keep awake only while the camera is rolling; every other state restores both.
    private func setDimmed(_ dimmed: Bool) {
        UIApplication.shared.isIdleTimerDisabled = dimmed
        guard let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else { return }
        if dimmed {
            if savedBrightness == nil { savedBrightness = screen.brightness }
            screen.brightness = Self.dimmedBrightness
        } else if let savedBrightness {
            screen.brightness = savedBrightness
            self.savedBrightness = nil
        }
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
            phaseTotalSeconds: max(1, phase.minutes * 60),
            isRecording: recordingState != .idle
        )
    }
    #endif

    private func startActivity() {
        #if canImport(ActivityKit)
        guard ActivityAuthorizationInfo().areActivitiesEnabled, let state = currentContentState() else { return }
        let attributes = FocusActivityAttributes(taskTitle: task?.title ?? "Focus")
        activity = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: phaseEndsAt))
        #endif
    }

    private func updateActivity() {
        #if canImport(ActivityKit)
        guard let activity, let state = currentContentState() else { return }
        // Stale at the phase's end: a suspended app can't push the next phase, so the widget
        // says the block is over instead of sitting at 0:00 as if nothing happened.
        Task { await activity.update(.init(state: state, staleDate: phaseEndsAt)) }
        #endif
    }

    private func endActivity() {
        #if canImport(ActivityKit)
        guard let activity else { return }
        self.activity = nil
        // `.default` leaves the ended card on the Lock Screen for up to four hours, still showing
        // its last countdown. That read as a session that never stopped.
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
        #endif
    }

    /// Any Activity still around at launch with no session restored belongs to
    /// a session that died with the app (force-quit, crash, update) and would otherwise sit on
    /// the Lock Screen counting down to nothing.
    static func endOrphanedActivities() {
        #if canImport(ActivityKit)
        for activity in Activity<FocusActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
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
