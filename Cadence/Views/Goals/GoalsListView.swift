import SwiftUI
import SwiftData

/// Active goals sorted by target date (soonest first, no-date last); completed and abandoned
/// ones archived separately below rather than mixed in or deleted.
struct GoalsListView: View {
    @Environment(\.modelContext) private var context
    @Query private var goals: [Goal]

    @State private var selected: Goal?

    private var active: [Goal] {
        goals.filter { $0.status == .active }
            .sorted { lhs, rhs in
                switch (lhs.targetDate, rhs.targetDate) {
                case let (l?, r?): return l < r
                case (nil, nil): return lhs.createdAt < rhs.createdAt
                case (nil, _): return false
                case (_, nil): return true
                }
            }
    }

    private var archived: [Goal] {
        goals.filter { $0.status != .active }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if goals.isEmpty {
                        emptyState
                    } else {
                        if active.isEmpty {
                            Text("No active goals right now.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            section(title: "Active", goals: active)
                        }
                        if !archived.isEmpty {
                            section(title: "Archived", goals: archived)
                        }
                    }
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .navigationTitle("Goals")
            .sheet(item: $selected) { goal in
                GoalDetailView(goal: goal)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No goals yet")
                .font(.headline)
            Text("Add something you're working toward, then link tasks to it as you go. Progress is tracked from how many of those tasks you complete.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func section(title: String, goals: [Goal]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(text: title)
            VStack(spacing: 0) {
                ForEach(goals) { goal in
                    Button {
                        selected = goal
                    } label: {
                        row(goal)
                    }
                    .buttonStyle(.plain)

                    if goal.id != goals.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    private func row(_ goal: Goal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: goal.category.symbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(goal.category.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let targetDate = goal.targetDate {
                    Text(Format.relativeDay(targetDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(goal.title)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(.primary)

            GoalProgressBar(progress: goal.progress)

            Text(goal.tasksList.isEmpty ? "No tasks linked yet" : "\(Int((goal.progress * 100).rounded()))% of \(goal.tasksList.count) linked \(goal.tasksList.count == 1 ? "task" : "tasks")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
    }
}

/// The same thin capsule-fill bar used for weekly completion trends in Reflect, so progress
/// reads consistently across the app.
struct GoalProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.canvas)
                Capsule().fill(Theme.accent).frame(width: max(4, geo.size.width * progress))
            }
        }
        .frame(height: 8)
    }
}
