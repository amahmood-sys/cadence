import SwiftUI
import SwiftData

struct FocusHomeView: View {
    @Query private var tasks: [TaskItem]
    @Environment(\.modelContext) private var modelContext
    @State private var focusTask: TaskItem?
    @State private var selectedStructure: FocusStructure = .deep45

    private var candidates: [TaskItem] {
        PriorityEngine.ranked(tasks.filter(\.status.isOpen))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let task = focusTask {
                        selectedTaskSection(task)
                    } else if candidates.isEmpty {
                        Text("Nothing to focus on yet. Add a task from Day.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(22)
                    } else {
                        candidatesList
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
            }
            .background(Theme.canvas)
        }
    }

    @ViewBuilder
    private func selectedTaskSection(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            VStack(alignment: .leading, spacing: 2) {
                Text("FOCUS")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Text(task.title)
                    .font(.system(size: 31, weight: .semibold, design: .default))
                Text("\(Format.duration(minutes: task.estimate ?? 0)) · \(task.category.label)")
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            // Structure picker
            VStack(alignment: .leading, spacing: 8) {
                Text("STRUCTURE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(FocusStructure.allCases, id: \.self) { structure in
                        Button(action: { selectedStructure = structure }) {
                            Text(structure.label)
                                .font(.system(size: 11, weight: .regular, design: .monospaced))
                                .foregroundStyle(selectedStructure == structure ? .white : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(selectedStructure == structure ? Theme.slate : Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }

            // Suggested line
            HStack(spacing: 6) {
                Circle().fill(Theme.moss).frame(width: 4, height: 4)
                Text("SUGGESTED FOR \(task.category.label.uppercased()) WORK OF THIS LENGTH")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.moss)
            }

            // Proposed plan
            VStack(alignment: .leading, spacing: 8) {
                let plan = FocusPlanner.plan(totalMinutes: task.estimate ?? 45, structure: selectedStructure)
                let now = Date()
                let startTime = Calendar.current.date(byAdding: .minute, value: 5, to: now) ?? now
                let endTime = startTime.addingTimeInterval(TimeInterval((task.estimate ?? 45) * 60))

                HStack(spacing: 0) {
                    ForEach(plan.phases, id: \.id) { phase in
                        VStack {
                            Text(String(format: "%02d", phase.minutes))
                                .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(phase.kind == .focus ? Theme.accent : Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .frame(height: 44)
                Text("\(Format.clock(startTime)) START · \(Format.clock(endTime)) END")
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            // Start button
            Button(action: { startFocus(task) }) {
                Text("Start \(Format.duration(minutes: task.estimate ?? 0))")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.slate, in: Capsule())
            }

            // Or pick something else
            VStack(alignment: .leading, spacing: 0) {
                Text("OR PICK SOMETHING ELSE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                VStack(spacing: 0) {
                    ForEach(Array(candidates.dropFirst()), id: \.id) { task in
                        Button(action: { focusTask = task; selectedStructure = .deep45 }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title)
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                        .foregroundStyle(.primary)
                                    Text("\(Format.duration(minutes: task.estimate ?? 0)) · \(task.category.label)")
                                        .font(.system(size: 12.5, weight: .regular, design: .rounded))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "play.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 26, height: 26)
                            }
                            .padding(.vertical, 12)
                            .padding(.horizontal, 12)
                        }
                        if task.id != candidates.dropFirst().last?.id {
                            Divider().padding(.horizontal, 12)
                        }
                    }
                }
            }
        }
    }

    private var candidatesList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("PICK SOMETHING TO WORK ON")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

            VStack(spacing: 0) {
                ForEach(candidates, id: \.id) { task in
                    Button(action: { focusTask = task }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title)
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.primary)
                                Text("\(Format.duration(minutes: task.estimate ?? 0)) · \(task.category.label)")
                                    .font(.system(size: 12.5, weight: .regular, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.slate)
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, 12)
                    }
                    if task.id != candidates.last?.id {
                        Divider().padding(.horizontal, 12)
                    }
                }
            }
        }
    }

    private func startFocus(_ task: TaskItem) {
        // Would navigate to focus session
    }
}

#Preview {
    FocusHomeView()
        .modelContainer(for: TaskItem.self, inMemory: true)
}
