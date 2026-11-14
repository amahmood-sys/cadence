import Foundation

/// Where a recorded focus session is. Pure: no camera, no clock — `FocusSessionController`
/// performs the side effects of each transition, so the rules here can be tested on their own.
enum FocusRecordingState: Equatable {
    /// Not a recorded session.
    case idle
    /// Counting 3-2-1 before a work block's recording starts.
    case countdown
    /// Camera on, screen locked except for Hold to end.
    case recording
    /// Pomodoro break between work blocks — nothing is recorded and the screen is unlocked.
    case onBreak
    case completed
    case broken

    enum Event: Equatable {
        case start
        case countdownFinished
        case blockEnded
        case breakEnded
        case leftForeground
        case cameraInterrupted
        /// Any touch while Strict mode is on.
        case strictTouch
        case holdCompleted
        case timerFinished
        case reset
    }

    /// Unlisted pairs leave the state unchanged — a late or duplicate event (the camera's
    /// interruption arriving right after the scene went inactive, say) must be harmless.
    func next(_ event: Event) -> FocusRecordingState {
        switch (self, event) {
        case (_, .reset):
            return .idle
        case (.idle, .start):
            return .countdown
        case (.countdown, .countdownFinished):
            return .recording
        case (.recording, .blockEnded):
            return .onBreak
        case (.onBreak, .breakEnded):
            return .countdown
        case (.countdown, .leftForeground), (.countdown, .cameraInterrupted), (.countdown, .strictTouch),
             (.recording, .leftForeground), (.recording, .cameraInterrupted), (.recording, .strictTouch):
            return .broken
        case (.countdown, .holdCompleted), (.recording, .holdCompleted),
             (.countdown, .timerFinished), (.recording, .timerFinished), (.onBreak, .timerFinished):
            return .completed
        default:
            return self
        }
    }

    /// The screen ignores every touch but Hold to end.
    var isLocked: Bool { self == .countdown || self == .recording }
}
