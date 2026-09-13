import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen banner + Dynamic Island for a running focus session. Display-only: there's no
/// pause/resume button here yet (that needs an App Intent wired back into
/// `FocusSessionController`), so this just mirrors whatever state the controller already pushed.
struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            lockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                // A single row: icon and countdown sit in the narrow leading/trailing columns
                // that curve around the sensor housing, so they stay one line and short. The
                // title + phase text — the part with unpredictable length — goes in .center,
                // which isn't affected by that curve, instead of a second .leading line that
                // was clipping against it and forcing the whole pill taller than it needed.
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.isBreak ? "cup.and.saucer.fill" : "timer")
                        .font(.title3)
                        .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    // `fixedSize()` made this claim as much width as it liked, which starved
                    // the center column down to zero and rendered it invisible rather than
                    // overlapping. Capping the center column's width instead guarantees this
                    // one a fixed remainder, so a plain single-line, truncating layout is
                    // enough — no forced sizing needed here at all.
                    countdown(context: context, font: .system(size: 18, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(context.attributes.taskTitle)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(context.state.isBreak
                             ? context.state.phaseLabel
                             : "\(context.state.phaseLabel) · Block \(context.state.phaseNumber) of \(context.state.totalFocusBlocks)")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: 170)
                }
            } compactLeading: {
                // Fixed widths on both sides — left unconstrained, the compact pill grows to
                // fill nearly the whole status bar on some devices instead of hugging the
                // sensor housing the way a compact Live Activity is supposed to.
                Image(systemName: context.state.isBreak ? "cup.and.saucer.fill" : "timer")
                    .font(.caption)
                    .frame(width: 18)
            } compactTrailing: {
                countdown(context: context, font: .caption2)
                    .monospacedDigit()
                    .frame(width: 46, alignment: .trailing)
            } minimal: {
                Image(systemName: context.state.isBreak ? "cup.and.saucer.fill" : "timer")
            }
            .widgetURL(URL(string: "cadence://focus"))
        }
    }

    private func lockScreenView(context: ActivityViewContext<FocusActivityAttributes>) -> some View {
        HStack(spacing: 18) {
            Image(systemName: context.state.isBreak ? "cup.and.saucer.fill" : "timer")
                .font(.title)
                .foregroundStyle(.white)
                .frame(width: 44)

            VStack(alignment: .leading, spacing: 5) {
                Text(context.state.isBreak ? context.state.phaseLabel : context.attributes.taskTitle)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !context.state.isBreak {
                    Text("\(context.state.phaseLabel) · \(context.state.phaseNumber) of \(context.state.totalFocusBlocks)")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }

            Spacer(minLength: 8)

            countdown(context: context, font: .system(size: 32, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .padding(20)
        .fontDesign(.rounded)
        .widgetURL(URL(string: "cadence://focus"))
    }

    /// Paused has no live deadline to count down to, so it shows the frozen remaining time as
    /// plain text instead of handing a stale `Date` to `Text(_:style: .timer)`.
    ///
    /// `Date()...endDate` traps if `endDate` is not in the future — a `ClosedRange` can't have
    /// its upper bound before its lower one. That's not a hypothetical: the phase can finish
    /// (or the app can be slow to push the next update) before this Activity's content
    /// refreshes, and a crashed widget extension renders as this exact "everything but the
    /// icon vanished" blank pill — the icon and title come from `context.attributes`/other
    /// regions that don't touch the invalid range, so they survive; only what this function
    /// builds disappears.
    @ViewBuilder
    private func countdown(context: ActivityViewContext<FocusActivityAttributes>, font: Font) -> some View {
        if context.state.isPaused {
            let seconds = context.state.pausedRemainingSeconds
            Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                .font(font)
        } else if context.state.endDate > Date() {
            Text(timerInterval: Date()...context.state.endDate, countsDown: true)
                .font(font)
        } else {
            Text("0:00")
                .font(font)
        }
    }
}
