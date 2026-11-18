import SwiftData
import SwiftUI

/// Picks open Apple Reminders to bring in as untimed tasks. Ticking them and tapping Add is the
/// approval; nothing is ticked up front. Reminders itself is never written to — the originals
/// stay where they are, and the person decides what to do with them there.
struct ReminderImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarService.self) private var calendarService
    @Environment(\.dismiss) private var dismiss

    @State private var reminders: [CalendarService.OpenReminder] = []
    @State private var selected: Set<String> = []
    @State private var loading = true
    @State private var errorMessage: String?

    /// shortcut: remembered per device, so a second device can offer the same reminder again;
    /// move into the store if that turns out to happen in practice.
    private static let importedKey = "cadence.importedReminders"
    private var imported: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Self.importedKey) ?? [])
    }

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(.secondary)
                } else if reminders.isEmpty {
                    Text("No open reminders left to bring in.").foregroundStyle(.secondary)
                } else {
                    Section {
                        ForEach(reminders) { reminder in
                            row(reminder)
                        }
                    } footer: {
                        Text("They arrive with no time set. Your reminders stay as they are.")
                    }
                }
            }
            .navigationTitle("From Reminders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? "Add" : "Add \(selected.count)") { add() }
                        .fontWeight(.semibold)
                        .disabled(selected.isEmpty)
                }
            }
        }
        .fontDesign(.rounded)
        .task { await load() }
    }

    private func row(_ reminder: CalendarService.OpenReminder) -> some View {
        let isOn = selected.contains(reminder.id)
        return Button {
            if isOn { selected.remove(reminder.id) } else { selected.insert(reminder.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? Theme.accent : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(reminder.title).foregroundStyle(.primary)
                    Text(subtitle(reminder))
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

    private func subtitle(_ reminder: CalendarService.OpenReminder) -> String {
        guard let due = reminder.due else { return reminder.listName }
        return "\(reminder.listName) · due \(due.formatted(date: .abbreviated, time: .omitted))"
    }

    private func load() async {
        do {
            let already = imported
            reminders = try await calendarService.openReminders().filter { !already.contains($0.id) }
        } catch {
            errorMessage = error.localizedDescription
        }
        loading = false
    }

    private func add() {
        let parser = LocalTaskParser()
        for reminder in reminders where selected.contains(reminder.id) {
            // The on-device parse only supplies a category and a typical length; the title is
            // kept exactly as written in Reminders.
            let parsed = parser.parse(reminder.title)
            let task = TaskItem(
                title: reminder.title,
                details: reminder.notes,
                estimatedMinutes: parsed.durationMinutes,
                importance: parsed.importance,
                category: parsed.category,
                dueDate: reminder.due,
                rawInput: reminder.title
            )
            task.source = .manual
            context.insert(task)
        }
        try? context.save()
        UserDefaults.standard.set(Array(imported.union(selected)), forKey: Self.importedKey)
        WidgetBridge.refresh(context: context)
        dismiss()
    }
}
