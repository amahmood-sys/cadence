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

    /// True only when the real store failed to load and `shared` fell back to an in-memory
    /// container. Nothing typed this session will survive it ending — `RootView` shows a
    /// standing warning whenever this is true, so that state is never silently mistaken for
    /// "no data yet."
    private(set) static var isUsingFallbackStore = false

    static let shared: ModelContainer = {
        let schema = Schema([
            TaskItem.self,
            FocusSessionRecord.self,
            Reflection.self,
            Preferences.self,
            ReminderRule.self,
            Habit.self,
            CheckIn.self,
        ])

        let cloudKit: ModelConfiguration.CloudKitDatabase = SyncSettings.iCloudSyncEnabled ? .automatic : .none

        let config: ModelConfiguration
        if let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let library = shared.appending(path: "Library")
            try? FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
            config = ModelConfiguration(
                schema: schema,
                url: library.appending(path: "Cadence.store"),
                cloudKitDatabase: cloudKit
            )
        } else {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: cloudKit)
        }

        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // A corrupt or migration-incompatible store would otherwise brick launch with no
            // recovery path; fall back to memory so the user can still capture work today.
            isUsingFallbackStore = true
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return try! ModelContainer(for: schema, configurations: [fallback])
        }
    }()
}

/// Whether this device mirrors its store to iCloud. Read once, at `AppContainer.shared`'s
/// construction, so it lives outside SwiftData entirely — the model container itself can't
/// store the setting that decides how the model container gets built.
enum SyncSettings {
    static let iCloudSyncKey = "cadence.iCloudSyncEnabled"

    /// Defaults to on, matching the behavior before this switch existed.
    static var iCloudSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: iCloudSyncKey) as? Bool ?? true
    }
}
