import SwiftUI
import SwiftData
import StoreKit

/// The timer screen. Owns no timing state itself — that lives in the controller, so closing
/// this view leaves the session running instead of ending it.
struct FocusSessionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(FocusSessionController.self) private var session
    @Environment(UndoCenter.self) private var undo
    @Environment(CalendarService.self) private var calendarService
    @Query private var preferenceRecords: [Preferences]
    @Environment(\.requestReview) private var requestReview
    @AppStorage("lastReviewPromptVersion") private var lastReviewPromptVersion = ""

    let task: TaskItem

    @State private var structure: FocusStructure = .pomodoro25
    @State private var draftPlan: FocusPlan?

    /// A focus plan has to be some length. A task carrying no duration gets a standard block
    /// to plan against — the structure picker below is where that gets adjusted.
    private var planningMinutes: Int { task.estimate ?? 30 }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            if session.finished {
                finishedView
            } else if session.isActive {
                runningView
            } else {
                planningView
            }
        }
        .onAppear {
            guard !session.isActive, !session.finished else { return }
            structure = FocusPlanner.recommendedStructure(
                totalMinutes: planningMinutes,
                category: task.category
            )
            draftPlan = FocusPlanner.plan(totalMinutes: planningMinutes, structure: structure)
        }
    }

    // MARK: - Planning

    private var planningView: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(.title)
                    .fontWeight(.bold)
                Text("\(Format.duration(minutes: task.estimate ?? 0)) estimated · \(task.category.label)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                ForEach(FocusStructure.allCases, id: \.self) { opt in
                    Button(action: { structure = opt }) {
                        Text(opt.label)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(structure == opt ? Theme.onAccent : .primary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(structure == opt ? Theme.accent : Color(.secondarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .onChange(of: structure) { _, newValue in
                draftPlan = FocusPlanner.plan(totalMinutes: planningMinutes, structure: newValue)
            }

            if let draftPlan {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        ForEach(draftPlan.phases, id: \.id) { phase in
                            Text("\(phase.minutes)")
                                .font(.footnote)
                                .foregroundStyle(phase.kind == .focus ? Theme.onAccent : .secondary)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(
                                    phase.kind == .focus ? Theme.accent : Color(.secondarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                        }
                    }
                    let startTime = Date().addingTimeInterval(TimeInterval(5 * 60))
                    let endTime = startTime.addingTimeInterval(TimeInterval(planningMinutes * 60))
                    Text("Starts \(Format.clock(startTime)), ends \(Format.clock(endTime))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(action: {
                guard let draftPlan else { return }
                session.start(task: task, plan: draftPlan, context: context)
            }) {
                Text("Start \(Format.duration(minutes: planningMinutes))")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)

            Button("Not now") { dismiss() }
                .font(.body)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .padding(.bottom, 16)
    }

    // MARK: - Running

    /// `TimelineView` drives its own redraws on a schedule. A `Timer.publish` stored on the
    /// view was measured not to repaint this screen at all — and because `secondsRemaining` is
    /// derived from a deadline, no observable property changes as it counts down, so nothing
    /// else was going to. Advancing phases hangs off that same schedule instead of a second
    /// mechanism that could fail independently.
    private var runningView: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            runningContent
                .onChange(of: context.date) { _, _ in session.advanceIfNeeded() }
        }
    }

    private var runningContent: some View {
        let phase = session.currentPhase
        let total = max(1, (phase?.minutes ?? 1) * 60)
        let remaining = session.secondsRemaining
        let progress = Double(total - remaining) / Double(total)

        // The background fills edge-to-edge on its own layer; the content stays inside the
        // safe area so the header doesn't slide up under the status bar / Dynamic Island.
        return ZStack {
            Color(red: 0.078, green: 0.086, blue: 0.102).ignoresSafeArea()
            runningLayout(phase: phase, remaining: remaining, progress: progress)
        }
        .environment(\.colorScheme, .dark)
        .animation(.snappy, value: remaining)
    }

    /// The timer screen is always dark, so it always takes each theme's dark-mode accent (the
    /// running content is pinned to `.dark` below).
    private var onDarkAccent: Color { Theme.accent }

    private func runningLayout(phase: FocusPhase?, remaining: Int, progress: Double) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close timer")
                Spacer()
                if let plan = session.plan {
                    let focusPhases = plan.phases.filter { $0.kind == .focus }
                    let currentFocusIndex = plan.phases[0...session.phaseIndex].filter { $0.kind == .focus }.count
                    Text("Block \(currentFocusIndex) of \(focusPhases.count) · \(durationLabel(phase?.minutes ?? 0))")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.top, 12)
            .padding(.horizontal, 20)

            Spacer(minLength: 24)

            VStack(spacing: 36) {
                Text(task.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.1), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(onDarkAccent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.snappy, value: progress)

                    VStack(spacing: 6) {
                        Text(Format.timer(remaining))
                            .font(.system(size: 64, weight: .light))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text(session.isPaused ? "Paused" : (phase?.kind.isBreak == true ? "Break until \(endsAt(remaining))" : "Until \(endsAt(remaining))"))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .frame(width: 280, height: 280)

                if let plan = session.plan {
                    HStack(spacing: 8) {
                        ForEach(Array(plan.phases.enumerated()), id: \.element.id) { index, _ in
                            Capsule()
                                .fill(index <= session.phaseIndex ? onDarkAccent : .white.opacity(0.15))
                                .frame(height: 4)
                        }
                    }
                    .padding(.horizontal, 40)
                }
            }

            Spacer(minLength: 24)

            HStack(spacing: 12) {
                Button(action: {
                    session.isPaused ? session.resume() : session.pause()
                }) {
                    Text(session.isPaused ? "Resume" : "Pause")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(.white.opacity(0.14), in: Capsule())
                }

                Button(action: { session.finishEarly() }) {
                    Text("Finish early")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(onDarkAccent, in: Capsule())
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
    }

    private func endsAt(_ remaining: Int) -> String {
        Format.clock(Date().addingTimeInterval(TimeInterval(remaining)))
    }

    private func durationLabel(_ minutes: Int) -> String {
        if minutes < 60 {
            return "\(minutes)m"
        } else {
            let hours = minutes / 60
            let mins = minutes % 60
            return mins == 0 ? "\(hours)h" : "\(hours)h \(mins)m"
        }
    }

    // MARK: - Finished

    private var finishedView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(Theme.accent)

            Text("Session complete")
                .font(.title2)
                .fontWeight(.semibold)

            VStack(spacing: 4) {
                Text("\(Format.duration(minutes: max(1, session.focusedSeconds / 60))) focused")
                if let estimate = task.estimate {
                    Text("Estimated \(Format.duration(minutes: estimate))")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)

            Spacer()

            Button("Mark task complete") {
                session.commit(context: context)
                task.complete()
                NotificationService.cancelTaskReminder(for: task)
                TaskActions(context: context, undo: undo, session: session, calendarService: calendarService,
                            preferences: preferenceRecords.first ?? Preferences())
                    .continueSeries(after: task)
                try? context.save()
                WidgetBridge.refresh(context: context)
                session.clear()
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button("Keep it open") {
                session.commit(context: context)
                session.clear()
                dismiss()
            }
            .padding(.bottom, 20)
        }
        .padding(Theme.gutter)
        .task { await askForReviewIfEarned() }
    }

    /// A finished session is the one moment the app has just delivered what it promises, so it's
    /// the right time to ask. Capped to once per app version, and only for sessions long enough
    /// to be real use rather than a test tap.
    private func askForReviewIfEarned() async {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard session.focusedSeconds >= 10 * 60, lastReviewPromptVersion != version else { return }
        lastReviewPromptVersion = version
        try? await Task.sleep(for: .seconds(1.5))
        requestReview()
    }
}

/// Shown above the tab bar whenever a session is running but its screen is closed.
struct FocusMiniBar: View {
    @Environment(FocusSessionController.self) private var session
    var onTap: () -> Void

    var body: some View {
        // Same schedule-driven redraw as the full screen, for the same reason.
        TimelineView(.periodic(from: .now, by: 1)) { _ in content }
    }

    private var content: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: session.isPaused ? "pause.fill" : "timer")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)

                VStack(alignment: .leading, spacing: 1) {
                    Text(session.task?.title ?? "Focus")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    Text(session.isPaused ? "Paused" : session.phaseLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Text(Format.timer(session.secondsRemaining))
                    .font(.subheadline.monospacedDigit())
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.quaternary, lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
        }
        .buttonStyle(.plain)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
