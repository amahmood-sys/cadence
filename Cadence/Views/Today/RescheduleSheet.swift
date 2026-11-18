import SwiftData
import SwiftUI

/// New times for work booked on an earlier day that's still open. The scheduler proposes;
/// nothing moves until the person taps Move, and they can untick any task to leave it be.
struct RescheduleSheet: View {
    let tasks: [TaskItem]

    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(UndoCenter.self) private var undo
    @Environment(\.dismiss) private var dismiss
    @Query private var allTasks: [TaskItem]
    @Query private var preferenceRecords: [Preferences]

    @State private var proposals: [UUID: ScheduleCandidate] = [:]
    @State private var selected: Set<UUID> = []

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(tasks) { task in
                        row(task)
                    }
                } footer: {
                    Text("Picked around your calendar and the rest of your plans. Nothing moves until you tap Move.")
                }
            }
            .navigationTitle("New times")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? "Move" : "Move \(selected.count)") { apply() }
                        .fontWeight(.semibold)
                        .disabled(selected.isEmpty)
                }
            }
        }
        .fontDesign(.rounded)
        .onAppear(perform: propose)
    }

    private func row(_ task: TaskItem) -> some View {
        let proposal = proposals[task.id]
        let isOn = selected.contains(task.id)
        return Button {
            guard proposal != nil else { return }
            if isOn { selected.remove(task.id) } else { selected.insert(task.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? Theme.accent : .secondary)
                    .opacity(proposal == nil ? 0.3 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).foregroundStyle(.primary)
                    Text(proposal.map(describe) ?? "No opening in the next week — it stays where it is.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func describe(_ candidate: ScheduleCandidate) -> String {
        let calendar = Calendar.current
        let day = calendar.isDateInToday(candidate.start) ? "Today"
            : calendar.isDateInTomorrow(candidate.start) ? "Tomorrow"
            : candidate.start.formatted(.dateTime.weekday(.wide))
        return "\(day), \(candidate.range)"
    }

    private func propose() {
        let profile = ProductivityProfile.build(from: allTasks)
        let engine = SchedulingEngine(
            workdayStartMinutes: preferences.workdayStartMinutes,
            workdayEndMinutes: preferences.workdayEndMinutes,
            minimumBreakMinutes: preferences.minimumBreakMinutes,
            productivity: profile
        )
        let ids = Set(tasks.map(\.id))
        let busy = calendarService.events + CaptureModel.scheduledBlocks(from: allTasks.filter { !ids.contains($0.id) })
        let items = tasks.map { task in
            // The booked length is what was planned; fall back to the estimate if it's missing.
            let minutes = task.scheduledEnd.flatMap { end in task.scheduledStart.map { Int(end.timeIntervalSince($0) / 60) } }
                ?? task.estimatedMinutes
            return (id: task.id, inputs: SchedulingInputs(
                durationMinutes: max(5, minutes),
                preferredDay: nil,
                explicitTime: nil,
                partOfDay: nil,
                deadline: task.dueDate.flatMap { $0 > Date() ? $0 : nil },
                importance: task.importance
            ))
        }
        proposals = engine.rehome(items, busy: busy)
        selected = Set(proposals.keys)
    }

    private func apply() {
        let moved = tasks.filter { selected.contains($0.id) }
        let previous = moved.map { (task: $0, start: $0.scheduledStart, end: $0.scheduledEnd, postponed: $0.postponedCount) }

        for task in moved {
            guard let slot = proposals[task.id] else { continue }
            task.schedule(start: slot.start, end: slot.end)
            task.postponedCount += 1
            resync(task)
        }
        try? context.save()
        WidgetBridge.refresh(context: context)
        dismiss()

        undo.offer(moved.count == 1 ? "Moved" : "Moved \(moved.count)") {
            for entry in previous {
                entry.task.scheduledStart = entry.start
                entry.task.scheduledEnd = entry.end
                entry.task.postponedCount = entry.postponed
                resync(entry.task)
            }
            try? context.save()
            WidgetBridge.refresh(context: context)
        }
    }

    /// Keeps the reminder and the Cadence calendar event on the task's current time.
    private func resync(_ task: TaskItem) {
        NotificationService.cancelTaskReminder(for: task)
        if preferences.notificationsEnabled { NotificationService.scheduleTaskReminder(for: task) }
        // A failed write keeps the old ID, so the existing event isn't orphaned.
        if preferences.calendarSyncEnabled, let id = calendarService.syncEvent(for: task) { task.calendarEventID = id }
    }
}
