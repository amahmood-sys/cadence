import SwiftUI
import SwiftData

struct FocusHomeView: View {
    @Query private var tasks: [TaskItem]
    @State private var focusTask: TaskItem?

    private var candidates: [TaskItem] {
        PriorityEngine.ranked(tasks.filter(\.status.isOpen))
    }

    private var recentSessions: [FocusSessionRecord] {
        tasks
            .flatMap(\.focusSessions)
            .filter { $0.endedAt != nil }
            .sorted { $0.startedAt > $1.startedAt }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if candidates.isEmpty {
                        Text("Nothing to focus on yet. Add a task from Today.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeading(text: "Pick something to work on")
                            VStack(spacing: 0) {
                                ForEach(candidates) { task in
                                    Button {
                                        focusTask = task
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(task.title)
                                                    .font(.body)
                                                    .foregroundStyle(.primary)
                                                Text(task.estimate.map { "\(Format.duration(minutes: $0)) · \(task.category.label)" } ?? task.category.label)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: "play.circle.fill")
                                                .font(.title2)
                                                .foregroundStyle(Theme.accent)
                                        }
                                        .padding(.vertical, 8)
                                    }
                                    .buttonStyle(.plain)
                                    if task.id != candidates.last?.id { Divider() }
                                }
                            }
                            .card()
                        }
                    }

                    if !recentSessions.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeading(text: "Recent sessions")
                            VStack(spacing: 0) {
                                ForEach(recentSessions.prefix(6)) { session in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(session.task?.title ?? "Deleted task")
                                                .font(.subheadline)
                                            Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                                                .font(.caption)
                                                .foregroundStyle(.tertiary)
                                        }
                                        Spacer()
                                        Text(Format.duration(minutes: session.elapsedMinutes))
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 6)
                                    if session.id != recentSessions.prefix(6).last?.id { Divider() }
                                }
                            }
                            .card()
                        }
                    }
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .navigationTitle("Focus")
            .toolbar { ToolbarItem(placement: .primaryAction) { SettingsButton() } }
        }
        .fullScreenCover(item: $focusTask) { task in
            FocusSessionView(task: task)
        }
    }
}
