import AppIntents
import Observation

/// Text handed in from Siri, Shortcuts, Spotlight or the Action button, waiting for `RootView`
/// to open the capture sheet with it. The intent only fills the box — the usual proposal still
/// has to be approved, so nothing reaches the store from outside the app without a tap.
@MainActor @Observable
final class CaptureInbox {
    static let shared = CaptureInbox()
    var pending: String?
}

struct AddToCadenceIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Cadence"
    static let description = IntentDescription("Opens Cadence with a task ready to schedule and approve.")
    // The approval sheet lives in the app, so the app has to come forward.
    static let openAppWhenRun = true

    @Parameter(title: "Task", requestValueDialog: "What do you need to do?")
    var text: String

    func perform() async throws -> some IntentResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .result() }
        await MainActor.run { CaptureInbox.shared.pending = trimmed }
        return .result()
    }
}

struct CadenceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddToCadenceIntent(),
            phrases: [
                "Add to \(.applicationName)",
                "Add a task in \(.applicationName)",
            ],
            shortTitle: "Add a task",
            systemImageName: "plus.circle"
        )
    }
}
