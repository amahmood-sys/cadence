import Testing
@testable import Cadence

struct FocusRecordingStateTests {
    private func run(_ events: [FocusRecordingState.Event], from state: FocusRecordingState = .idle) -> FocusRecordingState {
        events.reduce(state) { $0.next($1) }
    }

    @Test func singleBlockRecordsThenCompletes() {
        #expect(run([.start]) == .countdown)
        #expect(run([.start, .countdownFinished]) == .recording)
        #expect(run([.start, .countdownFinished, .timerFinished]) == .completed)
    }

    @Test func pomodoroRecordsWorkBlocksOnly() {
        let afterFirstBlock = run([.start, .countdownFinished, .blockEnded])
        #expect(afterFirstBlock == .onBreak)
        #expect(!afterFirstBlock.isLocked)
        #expect(run([.breakEnded, .countdownFinished], from: afterFirstBlock) == .recording)
    }

    @Test(arguments: [FocusRecordingState.Event.leftForeground, .cameraInterrupted, .strictTouch])
    func interruptionsBreakALockedSession(_ event: FocusRecordingState.Event) {
        #expect(FocusRecordingState.recording.next(event) == .broken)
        #expect(FocusRecordingState.countdown.next(event) == .broken)
    }

    @Test func breaksAreUnlocked() {
        // Leaving the app or touching the screen between blocks is allowed.
        #expect(FocusRecordingState.onBreak.next(.leftForeground) == .onBreak)
        #expect(FocusRecordingState.onBreak.next(.strictTouch) == .onBreak)
        #expect(FocusRecordingState.onBreak.next(.timerFinished) == .completed)
    }

    @Test func holdToEndCompletes() {
        #expect(FocusRecordingState.recording.next(.holdCompleted) == .completed)
        #expect(FocusRecordingState.countdown.next(.holdCompleted) == .completed)
    }

    @Test func endStatesIgnoreLateEvents() {
        // The camera's interruption notice can arrive just after the scene went inactive.
        #expect(run([.leftForeground, .cameraInterrupted, .timerFinished], from: .recording) == .broken)
        #expect(run([.leftForeground, .holdCompleted], from: .completed) == .completed)
    }

    @Test func idleIgnoresEverythingButStart() {
        for event: FocusRecordingState.Event in [.countdownFinished, .blockEnded, .breakEnded, .leftForeground,
                                                 .cameraInterrupted, .strictTouch, .holdCompleted, .timerFinished] {
            #expect(FocusRecordingState.idle.next(event) == .idle)
        }
    }

    @Test func resetAlwaysReturnsToIdle() {
        for state: FocusRecordingState in [.idle, .countdown, .recording, .onBreak, .completed, .broken] {
            #expect(state.next(.reset) == .idle)
        }
    }

    @Test func onlyCountdownAndRecordingLockTheScreen() {
        #expect(FocusRecordingState.countdown.isLocked)
        #expect(FocusRecordingState.recording.isLocked)
        for state: FocusRecordingState in [.idle, .onBreak, .completed, .broken] {
            #expect(!state.isLocked)
        }
    }
}
