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
    /// Only the main app opens this store — the widget extension never stands up a
    /// ModelContainer of its own (slow, and a common source of widget crashes). It reads a
    /// plain JSON snapshot the app writes into the same App Group container instead, via
    /// `WidgetSnapshot`. The App Group is still needed here so that snapshot handoff has
    /// somewhere shared to live; it's unrelated to CloudKit sync below.
    static let appGroupID = "group.com.aayanmahmood.cadence"

    /// Set when store creation fails and the app fell back to an in-memory-only store — nothing
    /// typed this launch will be saved. Checked by `RootView` to surface a banner instead of
    /// failing silently, same rule this app applies to AI failures.
    private(set) static var didFallBackToMemory = false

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
                url: library.appending(path: "Cadence.store"),
                cloudKitDatabase: .automatic
            )
        } else {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .automatic)
        }

        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // A corrupt or migration-incompatible store would otherwise brick launch with no
            // recovery path; fall back to memory so the user can still capture work today.
            didFallBackToMemory = true
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: [fallback])
        }
    }()
}
