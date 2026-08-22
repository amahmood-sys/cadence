import Foundation
import SwiftData
import WidgetKit

/// Publishes the widget's view of today. Called after anything that changes the schedule,
/// so the Home Screen never disagrees with the app.
enum WidgetBridge {
    static func refresh(context: ModelContext, now: Date = Date()) {
        let tasks = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []

        // Shared with TodayView and PlanView, so the widget's count of "today" can never
        // drift from the app's again — it previously undercounted an untimed task completed
        // today, since its own filter required `status.isOpen`, which a completed task fails.
        let today = TodayWorkList(tasks: tasks, now: now).all

        let entries = today
            .map { task in
                WidgetSnapshot.Entry(
                    id: task.id,
                    title: task.title,
                    start: task.scheduledStart,
                    end: task.scheduledEnd,
                    category: task.category.label,
                    isCompleted: task.status == .completed
                )
            }
            // Booked work first, in time order. Anything with no time yet trails at the end
            // instead of jumping ahead of commitments that already have a slot.
            .sorted { lhs, rhs in
                switch (lhs.start, rhs.start) {
                case let (left?, right?): left < right
                case (_?, nil): true
                default: false
                }
            }

        // Counted over the same set that is listed, carried-over work included, so the
        // "2/5" in the header always adds up against the rows underneath it.
        let snapshot = WidgetSnapshot(
            generatedAt: now,
            entries: entries,
            completedToday: today.filter { $0.status == .completed }.count,
            plannedToday: today.count,
            remainingMinutes: today
                .filter { $0.status != .completed }
                .reduce(0) { $0 + ($1.estimate ?? 0) }
        )

        WidgetSnapshotStore.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
