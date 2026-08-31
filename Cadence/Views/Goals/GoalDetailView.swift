import SwiftUI
import SwiftData

/// Linked tasks plus the derived progress bar. Marking the goal completed or abandoned doesn't
/// touch the tasks themselves — they stay exactly as they are, just no longer counted toward
/// an active goal.
struct GoalDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var goal: Goal

    @State private var showEditor = false
    @State private var showDeleteConfirmation = false

    private var openTasks: [TaskItem] { goal.tasksList.filter { $0.status.isOpen } }
    private var doneTasks: [TaskItem] { goal.tasksList.filter { !$0.status.isOpen } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    progressCard
                    if !openTasks.isEmpty {
                        taskSection(title: "Open", tasks: openTasks)
                    }
                    if !doneTasks.isEmpty {
                        taskSection(title: "Done", tasks: doneTasks)
                    }
                    if goal.tasksList.isEmpty {
                        Text("No tasks linked yet. Attach this goal from a task's detail screen or when you're creating a new one.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                    }
                    statusActions
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { showEditor = true }
                }
            }
            .sheet(isPresented: $showEditor) {
                GoalComposerView(goal: goal)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: goal.category.symbol)
                    .foregroundStyle(.secondary)
                Text(goal.category.label)
                    .foregroundStyle(.secondary)
                if goal.status != .active {
                    Text("· \(goal.status.label)")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)

            Text(goal.title)
                .font(.title2)
                .fontWeight(.semibold)

            if !goal.details.isEmpty {
                Text(goal.details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let targetDate = goal.targetDate {
                Label(Format.relativeDay(targetDate), systemImage: "calendar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Progress")
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
                Text("\(Int((goal.progress * 100).rounded()))%")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            GoalProgressBar(progress: goal.progress)
                .frame(height: 10)
            Text(goal.tasksList.isEmpty
                 ? "Nothing linked yet"
                 : "\(doneTasks.count) of \(goal.tasksList.count) linked \(goal.tasksList.count == 1 ? "task" : "tasks") done")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .card()
    }

    private func taskSection(title: String, tasks: [TaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: title)
            VStack(spacing: 0) {
                ForEach(tasks) { task in
                    HStack {
                        Image(systemName: task.status.isOpen ? "circle" : "checkmark.circle.fill")
                            .foregroundStyle(task.status.isOpen ? .secondary : Theme.moss)
                        Text(task.title)
                            .font(.subheadline)
                            .foregroundStyle(task.status.isOpen ? .primary : .secondary)
                            .strikethrough(!task.status.isOpen)
                        Spacer()
                    }
                    .padding(.vertical, 8)

                    if task.id != tasks.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    private var statusActions: some View {
        VStack(spacing: 8) {
            if goal.status != .active {
                Button("Reopen goal") {
                    goal.status = .active
                    save()
                }
            }
            if goal.status != .completed {
                Button("Mark completed") {
                    goal.status = .completed
                    save()
                }
            }
            if goal.status != .abandoned {
                Button("Abandon", role: .destructive) {
                    goal.status = .abandoned
                    save()
                }
            }
            Button("Delete goal", role: .destructive) {
                showDeleteConfirmation = true
            }
        }
        .frame(maxWidth: .infinity)
        .confirmationDialog(
            "Delete this goal?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteGoal()
            }
        } message: {
            Text(goal.tasksList.isEmpty
                 ? "This can't be undone."
                 : "Linked tasks stay — they just won't be attached to a goal anymore. This can't be undone.")
        }
    }

    private func save() {
        try? context.save()
    }

    private func deleteGoal() {
        context.delete(goal)
        try? context.save()
        dismiss()
    }
}
