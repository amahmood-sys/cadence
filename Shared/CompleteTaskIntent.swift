import AppIntents
import Foundation
import WidgetKit

/// Ticks a task off from the Today widget. The extension can't open the store (see
/// `WidgetSnapshot`), so this records the ID in the App Group and marks the snapshot done so
/// the widget updates at once. The app applies the real completion — series, reminders,
/// focus time — the next time it runs, through `WidgetCompletions.apply`.
struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete task"
    static let isDiscoverable = false

    @Parameter(title: "Task ID")
    var taskID: String

    init() {}
    init(taskID: UUID) { self.taskID = taskID.uuidString }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: taskID) else { return .result() }
        WidgetCompletions.add(id)

        var snapshot = WidgetSnapshotStore.read()
        snapshot.markCompleted(id)
        snapshot.nextDays = snapshot.nextDays?.map { var day = $0; day.markCompleted(id); return day }
        WidgetSnapshotStore.write(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: "CadenceTodaySchedule")
        return .result()
    }
}

/// Task IDs ticked in the widget and not yet applied by the app.
enum WidgetCompletions {
    private static let key = "cadence.widgetCompletions"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) }

    static var pending: Set<UUID> {
        Set((defaults?.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    static func add(_ id: UUID) {
        defaults?.set((pending.union([id])).map(\.uuidString), forKey: key)
    }

    static func clear(_ ids: Set<UUID>) {
        defaults?.set(pending.subtracting(ids).map(\.uuidString), forKey: key)
    }
}

extension WidgetSnapshot {
    mutating func markCompleted(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }), !entries[index].isCompleted else { return }
        entries[index].isCompleted = true
        completedToday += 1
    }
}
