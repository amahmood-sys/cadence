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
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text(task.title)
                    .font(.title2)
                    .fontWeight(.semibold)
                Text(task.estimate.map { "\(Format.duration(minutes: $0)) estimated" } ?? "No duration set")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(text: "Focus structure")
                Picker("Structure", selection: $structure) {
                    ForEach(FocusStructure.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: structure) { _, newValue in
                    draftPlan = FocusPlanner.plan(totalMinutes: planningMinutes, structure: newValue)
                }
            }

            if let draftPlan {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeading(text: "Proposed plan")
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(draftPlan.phases.enumerated()), id: \.element.id) { index, phase in
                            HStack {
                                Text("\(index + 1)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 20, alignment: .leading)
                                Text(phase.kind.label)
                                    .foregroundStyle(phase.kind.isBreak ? .secondary : .primary)
                                Spacer()
                                Text("\(phase.minutes) min")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                        }
                    }
                    .card()
                }
            }

            Spacer()

            Button("Start") {
                guard let draftPlan else { return }
                session.start(task: task, plan: draftPlan, context: context)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity)

            Button("Not now") { dismiss() }
                .frame(maxWidth: .infinity)
        }
        .padding(Theme.gutter)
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

        return VStack(spacing: 34) {
            HStack {
                // Closing leaves the session running; the pill on the tab bar brings it back.
                Button {
                    dismiss()
                } label: {
                    Label("Close", systemImage: "chevron.down")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .background(Theme.surface, in: Circle())
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.top, 8)

            Spacer()

            Text(task.title.uppercased())
                .font(.caption)
                .kerning(1.2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Text(Format.timer(remaining))
                .font(.system(size: 72, weight: .thin, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())

            ProgressView(value: Double(total - remaining), total: Double(total))
                .tint(phase?.kind.isBreak == true ? .secondary : Theme.accent)
                .padding(.horizontal, 40)

            Text(session.isPaused ? "Paused" : session.phaseLabel)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if phase?.kind.isBreak == true, !session.isPaused {
                Text("Step away from the screen.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            HStack(spacing: 32) {
                Button(session.isPaused ? "Resume" : "Pause") {
                    session.isPaused ? session.resume() : session.pause()
                }
                .buttonStyle(.bordered)

                Button("Finish early") { session.finishEarly() }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
            }
            .padding(.bottom, 40)
        }
        .padding(Theme.gutter)
        .animation(.snappy, value: remaining)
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
