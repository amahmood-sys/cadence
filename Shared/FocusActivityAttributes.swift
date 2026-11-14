import ActivityKit
import Foundation

/// Drives the Lock Screen banner and Dynamic Island for a running focus session. Synced into
/// both `Cadence` and `CadenceWidgets` (same pattern as `WidgetSnapshot`), since ActivityKit
/// needs the identical `ActivityAttributes` type available to whichever process starts the
/// Activity and whichever process renders it.
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "Focus" / "Break" / "Long break" — `FocusPhaseKind.label`.
        var phaseLabel: String
        var isBreak: Bool
        /// 1-based position among focus blocks only, e.g. "2 of 4" — breaks don't count.
        var phaseNumber: Int
        var totalFocusBlocks: Int
        var isPaused: Bool
        /// Meaningful only while `!isPaused` — the same wall-clock deadline
        /// `FocusSessionController` already tracks, handed straight to `Text(_:style: .timer)`
        /// so the countdown renders live with no polling, even while the app is suspended.
        var endDate: Date
        /// Meaningful only while `isPaused` — frozen at the moment of pausing, since there's no
        /// live deadline to count down to until it resumes.
        var pausedRemainingSeconds: Int
        /// Length of the current phase, so the progress bar can show how far through it is.
        var phaseTotalSeconds: Int
        /// A Focus Recording session. During a work block the camera is rolling and the
        /// Activity drops its buttons, since nothing may interrupt it; during a break it only
        /// labels the session.
        var isRecording: Bool
    }

    let taskTitle: String
}
