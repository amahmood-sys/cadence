import SwiftUI
import SwiftData

/// Opened by tapping a task. Everything the capture flow guessed stays editable here — what a
/// task involves, how long it takes and when it belongs all become clearer after you start it,
/// and nothing about it should be frozen by having been approved once.
struct TaskDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(CalendarService.self) private var calendarService
    @Query private var preferences: [Preferences]
    @Query(filter: #Predicate<Goal> { $0.statusRaw == "active" }, sort: \Goal.title)
    private var activeGoals: [Goal]

    @Bindable var task: TaskItem
    var onStartFocus: (() -> Void)?

    private let durationOptions = [10, 15, 20, 30, 45, 60, 90, 120, 180, 240]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    schedule
                    notes
                    facts
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 60)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .dismissKeyboardOnTap()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { save(); dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if task.status.isOpen, onStartFocus != nil {
                        Button {
                            save()
                            dismiss()
                            onStartFocus?()
                        } label: {
                            Label("Focus", systemImage: "play.fill")
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Task", text: $task.title, axis: .vertical)
                .font(.title2)
                .fontWeight(.semibold)
                .textFieldStyle(.plain)

            // Same tappable chips as the capture sheet, so a value never looks more settled
            // just because it has been approved once.
            FlowLayout(spacing: 8) {
                durationChip
                importanceChip
                categoryChip
                if task.goal != nil || !activeGoals.isEmpty {
                    goalChip
                }
            }
        }
    }

    private var durationChip: some View {
        Menu {
            Button {
                task.estimate = nil
                task.userAdjustedEstimate = true
                save()
            } label: {
                label("No duration", checked: task.estimate == nil)
            }
            Divider()
            ForEach(durationOptions, id: \.self) { minutes in
                Button {
                    task.estimate = minutes
                    task.userAdjustedEstimate = true
                    // Keep the booked slot the length it claims to be, or the timeline and the
                    // widget would keep showing the old range.
                    if let start = task.scheduledStart {
                        task.scheduledEnd = start.addingTimeInterval(TimeInterval(minutes * 60))
                    }
                    save()
                } label: {
                    label(Format.duration(minutes: minutes), checked: minutes == task.estimate)
                }
            }
        } label: {
            chip(task.estimate.map { Format.duration(minutes: $0) } ?? "No duration", system: "clock")
        }
    }

    private var importanceChip: some View {
        Menu {
            ForEach(Importance.allCases.reversed(), id: \.self) { level in
                Button {
                    task.importance = level
                    save()
                } label: {
                    label(level.label, checked: level == task.importance)
                }
            }
        } label: {
            chip(task.importance.label, system: "flag")
        }
    }

    private var categoryChip: some View {
        Menu {
            ForEach(TaskCategory.allCases, id: \.self) { category in
                Button {
                    task.category = category
                    save()
                } label: {
                    label(category.label, checked: category == task.category)
                }
            }
        } label: {
            chip(task.category.label, system: task.category.symbol)
        }
    }

    private var goalChip: some View {
        Menu {
            Button {
                task.goal = nil
                save()
            } label: {
                label("No goal", checked: task.goal == nil)
            }
            Divider()
            ForEach(activeGoals) { goal in
                Button {
                    task.goal = goal
                    save()
                } label: {
                    label(goal.title, checked: goal.id == task.goal?.id)
                }
            }
        } label: {
            chip(task.goal?.title ?? "No goal", system: "target")
        }
    }

    @ViewBuilder
    private func label(_ text: String, checked: Bool) -> some View {
        if checked {
            Label(text, systemImage: "checkmark")
        } else {
            Text(text)
        }
    }

    // MARK: - When

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: "When")
            VStack(alignment: .leading, spacing: 14) {
                if task.scheduledStart != nil {
                    DatePicker(
                        "Starts",
                        selection: Binding(
                            get: { task.scheduledStart ?? Date() },
                            set: { setStart($0) }
                        ),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.compact)

                    HStack {
                        Text("Ends")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(task.scheduledEnd.map(Format.clock) ?? "—")
                    }
                    .font(.subheadline)

                    Button("Remove the time", role: .destructive) { clearSchedule() }
                        .font(.subheadline)
                } else {
                    Button("Give it a time") { setStart(defaultStart) }
                        .font(.subheadline)
                }

                Divider()

                if task.dueDate != nil {
                    DatePicker(
                        "Due",
                        selection: Binding(
                            get: { task.dueDate ?? Date() },
                            set: { task.dueDate = $0; save() }
                        ),
                        displayedComponents: [.date]
                    )
                    .datePickerStyle(.compact)

                    Button("Remove the deadline", role: .destructive) {
                        task.dueDate = nil
                        save()
                    }
                    .font(.subheadline)
                } else {
                    Button("Add a deadline") {
                        task.dueDate = defaultStart
                        save()
                    }
                    .font(.subheadline)
                }
            }
            .card()
        }
    }

    /// Opens the picker somewhere sensible instead of defaulting to this exact second.
    private var defaultStart: Date {
        let calendar = Calendar.current
        let next = calendar.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
        return calendar.date(bySetting: .minute, value: 0, of: next) ?? next
    }

    private func setStart(_ start: Date) {
        // A booked slot needs a length, so giving a durationless task a time gives it one too.
        // The chip above updates with it, so the number is never decided out of sight.
        if task.estimate == nil { task.estimate = 30 }
        task.schedule(start: start, end: start.addingTimeInterval(task.estimatedDuration))
        NotificationService.cancelTaskReminder(for: task)
        if preferences.first?.notificationsEnabled ?? true {
            NotificationService.scheduleTaskReminder(for: task)
        }
        if preferences.first?.calendarSyncEnabled ?? false {
            task.calendarEventID = calendarService.syncEvent(for: task)
        }
        save()
    }

    private func clearSchedule() {
        task.scheduledStart = nil
        task.scheduledEnd = nil
        if task.status == .scheduled { task.status = .inbox }
        NotificationService.cancelTaskReminder(for: task)
        calendarService.removeEvent(for: task)
        task.calendarEventID = nil
        save()
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeading(text: "Notes")
            TextField("What does this involve?", text: $task.details, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(4...14)
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    @ViewBuilder
    private var facts: some View {
        let rows = factRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeading(text: "Record")
                VStack(spacing: 8) {
                    ForEach(rows, id: \.0) { label, value in
                        HStack {
                            Text(label).foregroundStyle(.secondary)
                            Spacer()
                            Text(value)
                        }
                        .font(.subheadline)
                    }
                }
                .card()
            }
        }
    }

    private var factRows: [(String, String)] {
        // No "Due" row: the deadline is editable up in When, and showing it twice invited
        // edits in the place that could not accept them.
        var rows: [(String, String)] = []
        if task.actualMinutes > 0 {
            rows.append(("Time spent", Format.duration(minutes: task.actualMinutes)))
        }
        if !task.focusSessionsList.isEmpty {
            rows.append(("Focus sessions", "\(task.focusSessionsList.count)"))
        }
        if task.postponedCount > 0 {
            rows.append(("Postponed", "\(task.postponedCount) times"))
        }
        if task.aiGenerated {
            rows.append(("Captured", "Interpreted by AI"))
        }
        rows.append(("Status", task.status.label))
        return rows
    }

    /// Carries a chevron so it reads as something you can change, not a static badge.
    private func chip(_ text: String, system: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: system).font(.caption)
            Text(text).font(.subheadline)
            Image(systemName: "chevron.down")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.surface, in: Capsule())
        .foregroundStyle(.primary)
    }

    private func save() {
        task.updatedAt = Date()
        try? context.save()
        WidgetBridge.refresh(context: context)
    }
}
