import SwiftUI
import SwiftData

@main
struct CadenceApp: App {
    init() {
        Typography.applyRoundedNavigationTitles()
        NotificationService.startForegroundAlerts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(AppContainer.shared)
    }
}

enum AppContainer {
    /// Both the app and the widget extension open this same store, so it has to live in the
    /// shared App Group container — either process's private container would be invisible
    /// to the other.
    static let appGroupID = "group.com.aayanmahmood.cadence"

    static let shared: ModelContainer = {
        let schema = Schema([
            TaskItem.self,
            FocusSessionRecord.self,
            Reflection.self,
            Preferences.self,
            ReminderRule.self,
            Goal.self,
            Habit.self,
            CheckIn.self,
        ])

        let config: ModelConfiguration
        if let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let library = shared.appending(path: "Library")
            try? FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
            config = ModelConfiguration(
                schema: schema,
                url: library.appending(path: "Cadence.store")
            )
        } else {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        }

        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // A corrupt or migration-incompatible store would otherwise brick launch with no
            // recovery path; fall back to memory so the user can still capture work today.
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: [fallback])
        }
    }()
}
