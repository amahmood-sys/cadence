import SwiftUI
import SwiftData

/// The timer screen. Owns no timing state itself — that lives in the controller, so closing
/// this view leaves the session running instead of ending it.
struct FocusSessionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(FocusSessionController.self) private var session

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
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("FOCUS")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Text(task.title)
                    .font(.system(size: 31, weight: .semibold, design: .default))
                Text("\(Format.duration(minutes: task.estimate ?? 0)) estimated · \(task.category.label)")
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 8)

            VStack(alignment: .leading, spacing: 8) {
                Text("STRUCTURE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(FocusStructure.allCases, id: \.self) { opt in
                        Button(action: { structure = opt }) {
                            Text(opt.label)
                                .font(.system(size: 11, weight: .regular, design: .monospaced))
                                .foregroundStyle(structure == opt ? .white : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(structure == opt ? Theme.slate : Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .onChange(of: structure) { _, newValue in
                    draftPlan = FocusPlanner.plan(totalMinutes: planningMinutes, structure: newValue)
                }
            }

            if let draftPlan {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 0) {
                        ForEach(draftPlan.phases, id: \.id) { phase in
                            VStack {
                                Text(String(format: "%02d", phase.minutes))
                                    .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                                    .foregroundStyle(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(phase.kind == .focus ? Theme.accent : Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .frame(height: 44)
                    let startTime = Date().addingTimeInterval(TimeInterval(5 * 60))
                    let endTime = startTime.addingTimeInterval(TimeInterval(planningMinutes * 60))
                    Text("\(Format.clock(startTime)) START · \(Format.clock(endTime)) END")
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(action: {
                guard let draftPlan else { return }
                session.start(task: task, plan: draftPlan, context: context)
            }) {
                Text("Start \(Format.duration(minutes: planningMinutes))")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.slate, in: Capsule())
            }

            Button("Not now") { dismiss() }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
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
        .animation(.snappy, value: remaining)
    }

    private func runningLayout(phase: FocusPhase?, remaining: Int, progress: Double) -> some View {
        VStack(spacing: 24) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 38, height: 38)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                Spacer()
                if let plan = session.plan {
                    let focusPhases = plan.phases.filter { $0.kind == .focus }
                    let currentFocusIndex = plan.phases[0...session.phaseIndex].filter { $0.kind == .focus }.count
                    Text("BLOCK \(currentFocusIndex) OF \(focusPhases.count) · \(durationLabel(phase?.minutes ?? 0))")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.top, 20)
            .padding(.horizontal, 20)

            Spacer()

            VStack(spacing: 32) {
                Text(task.title)
                    .font(.system(size: 24, weight: .semibold, design: .default))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.08), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(phase?.kind.isBreak == true ? Theme.moss : Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.snappy, value: progress)

                    VStack(spacing: 4) {
                        Text(Format.timer(remaining))
                            .font(.system(size: 64, weight: .thin, design: .monospaced))
                            .tracking(-1.2)
                            .foregroundStyle(.white)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(phase?.kind.isBreak == true ? "BREAK" : "FOCUS")
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .frame(width: 288, height: 288)

                if let plan = session.plan {
                    HStack(spacing: 8) {
                        ForEach(Array(plan.phases.enumerated()), id: \.element.id) { index, _ in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(index <= session.phaseIndex ? Theme.accent : Theme.accent.opacity(0.2))
                                .frame(height: 4)
                        }
                    }
                    .frame(height: 4)
                    .padding(.horizontal, 20)
                }
            }

            Spacer()

            HStack(spacing: 12) {
                Button(action: {
                    session.isPaused ? session.resume() : session.pause()
                }) {
                    Text(session.isPaused ? "Resume" : "Pause")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(.white.opacity(0.1), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
                }

                Button(action: { session.finishEarly() }) {
                    Text("Finish early")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(.white.opacity(0.1), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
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
