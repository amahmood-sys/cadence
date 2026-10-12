import AppIntents

/// Wired up by the app at launch. The intents below are `LiveActivityIntent`s, so iOS runs them
/// in the app's process even when a tap comes from the Lock Screen or Dynamic Island — which is
/// the only place `FocusSessionController` exists. In the widget extension these hooks stay nil.
enum FocusIntentBridge {
    nonisolated(unsafe) static var togglePause: (@MainActor () -> Void)?
    nonisolated(unsafe) static var finishEarly: (@MainActor () -> Void)?
}

struct TogglePauseFocusIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or resume focus"

    func perform() async throws -> some IntentResult {
        await MainActor.run { FocusIntentBridge.togglePause?() }
        return .result()
    }
}

struct FinishFocusIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Finish focus session"

    func perform() async throws -> some IntentResult {
        await MainActor.run { FocusIntentBridge.finishEarly?() }
        return .result()
    }
}
