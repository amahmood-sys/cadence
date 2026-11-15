import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Lock Screen banner + Dynamic Island for a running focus session. Everything here is a
/// mirror of whatever state the controller last pushed; the Pause and Finish buttons are
/// `LiveActivityIntent`s that run back in the app and change that state.
struct FocusLiveActivity: Widget {
    /// A theme's own accent can't be read from the widget process, so the Activity uses one soft
    /// tone that holds up on the always-dark Island and Lock Screen card.
    private static let accent = Color(red: 0.64, green: 0.66, blue: 0.93)
    private static let ink = Color(red: 0.078, green: 0.086, blue: 0.102)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            lockScreenView(context: context)
                .activityBackgroundTint(Self.ink.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                // One region carrying the whole layout. Text in the narrow leading/trailing
                // columns clips against the curve around the sensor housing, and a long task
                // title there starves its neighbour; the bottom region is full width.
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 16) {
                        HStack(alignment: .firstTextBaseline) {
                            titleBlock(context: context)
                            Spacer(minLength: 8)
                            countdown(context: context, font: .system(size: 28, weight: .semibold, design: .rounded))
                                .foregroundStyle(Self.accent)
                        }
                        if !(context.state.isRecording && !context.state.isBreak) {
                        HStack(spacing: 10) {
                            Button(intent: TogglePauseFocusIntent()) {
                                Text(context.state.isPaused ? "Resume" : "Pause")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(.white.opacity(0.14), in: Capsule())
                            }
                            Button(intent: FinishFocusIntent()) {
                                Text("Finish early")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Self.ink)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Self.accent, in: Capsule())
                            }
                        }
                        .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                // Fixed widths on both sides — left unconstrained, the compact pill grows to
                // fill nearly the whole status bar instead of hugging the sensor housing.
                Image(systemName: icon(context))
                    .font(.caption)
                    .foregroundStyle(iconColor(context))
                    .frame(width: 18)
            } compactTrailing: {
                countdown(context: context, font: .system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Self.accent)
                    .frame(width: 46, alignment: .trailing)
            } minimal: {
                Image(systemName: icon(context))
                    .foregroundStyle(iconColor(context))
            }
            .widgetURL(URL(string: "cadence://focus"))
        }
    }

    private func lockScreenView(context: ActivityViewContext<FocusActivityAttributes>) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                titleBlock(context: context)
                Spacer(minLength: 8)
                countdown(context: context, font: .system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(Self.accent)
            }
            progressBar(context: context)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .foregroundStyle(.white)
        .fontDesign(.rounded)
        .widgetURL(URL(string: "cadence://focus"))
    }

    private func titleBlock(context: ActivityViewContext<FocusActivityAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(context.attributes.taskTitle)
                .font(.body.weight(.semibold))
                .lineLimit(1)
            Text(subtitle(context: context))
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
        }
    }

    private func icon(_ context: ActivityViewContext<FocusActivityAttributes>) -> String {
        if context.state.isBreak { return "cup.and.saucer.fill" }
        return context.state.isRecording ? "record.circle" : "timer"
    }

    private func iconColor(_ context: ActivityViewContext<FocusActivityAttributes>) -> Color {
        context.state.isRecording && !context.state.isBreak ? .red : Self.accent
    }

    private func subtitle(context: ActivityViewContext<FocusActivityAttributes>) -> String {
        let state = context.state
        if context.isStale, !state.isPaused {
            return state.isBreak ? "Break's over · open Cadence" : "Block done · open Cadence"
        }
        var place = state.isBreak ? state.phaseLabel : "Block \(state.phaseNumber) of \(state.totalFocusBlocks)"
        if state.isRecording { place = state.isBreak ? "Recorded session · \(place)" : "Recording · \(place)" }
        if state.isPaused { return "\(place) · Paused" }
        return "\(place) · until \(state.endDate.formatted(date: .omitted, time: .shortened))"
    }

    /// A paused phase has no live deadline, so the bar freezes at where it stopped instead of
    /// handing the system a stale range.
    @ViewBuilder
    private func progressBar(context: ActivityViewContext<FocusActivityAttributes>) -> some View {
        let state = context.state
        let total = max(1, state.phaseTotalSeconds)
        if state.isPaused {
            ProgressView(value: Double(total - min(total, state.pausedRemainingSeconds)), total: Double(total))
                .tint(Self.accent)
        } else {
            let start = state.endDate.addingTimeInterval(-TimeInterval(total))
            ProgressView(timerInterval: start...state.endDate, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(Self.accent)
        }
    }

    /// Paused has no live deadline to count down to, so it shows the frozen remaining time as
    /// plain text instead of handing a stale `Date` to `Text(timerInterval:)`.
    ///
    /// `Date()...endDate` traps if `endDate` is not in the future — a `ClosedRange` can't have
    /// its upper bound before its lower one — and the phase can finish before this Activity's
    /// content gets refreshed.
    @ViewBuilder
    private func countdown(context: ActivityViewContext<FocusActivityAttributes>, font: Font) -> some View {
        if context.state.isPaused {
            let seconds = context.state.pausedRemainingSeconds
            Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                .font(font)
                .monospacedDigit()
        } else if context.state.endDate > Date() {
            Text(timerInterval: Date()...context.state.endDate, countsDown: true)
                .font(font)
                .monospacedDigit()
        } else {
            Text("0:00")
                .font(font)
                .monospacedDigit()
        }
    }
}
