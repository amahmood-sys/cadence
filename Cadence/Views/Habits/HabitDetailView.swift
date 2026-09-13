import SwiftUI
import SwiftData

private enum GridMode: String, CaseIterable {
    case month = "Month"
    case year = "Year"
}

struct HabitDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var habit: Habit

    @State private var mode: GridMode = .month
    @State private var monthAnchor = Date()
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var tappedDate: IdentifiableDate?
    @State private var showEditor = false
    @State private var showDeleteConfirmation = false

    private let calendar = Calendar.current

    private var checkInsByDay: [Date: CheckIn] {
        Dictionary(uniqueKeysWithValues: habit.checkInsList.map { (calendar.startOfDay(for: $0.date), $0) })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    modePicker
                    gridNav
                    HabitGridView(
                        habit: habit,
                        checkIns: checkInsByDay,
                        scope: mode == .month ? .month(monthAnchor) : .year(year),
                        onTapDay: { tappedDate = IdentifiableDate($0) }
                    )
                    .card()
                    recentNotes
                    archiveAndDelete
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
            .sheet(item: $tappedDate) { wrapped in
                CheckInEntryView(habit: habit, date: wrapped.date)
            }
            .sheet(isPresented: $showEditor) {
                HabitComposerView(habit: habit)
            }
            .confirmationDialog(
                "Delete this habit?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive, action: deleteHabit)
            } message: {
                Text("Every check-in logged for it goes too. This can't be undone.")
            }
        }
    }

    private var archiveAndDelete: some View {
        VStack(spacing: 8) {
            Button(habit.archived ? "Unarchive" : "Archive") {
                habit.archived.toggle()
                try? context.save()
            }
            Button("Delete habit", role: .destructive) {
                showDeleteConfirmation = true
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func deleteHabit() {
        context.delete(habit)
        try? context.save()
        dismiss()
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: habit.icon)
                .font(.title2)
                .foregroundStyle(Color(hex: habit.colorHex))
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.name)
                    .font(.title3)
                    .fontWeight(.semibold)
                Text(habit.frequency.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var modePicker: some View {
        Picker("View", selection: $mode) {
            ForEach(GridMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private var gridNav: some View {
        HStack {
            Button {
                if mode == .month {
                    monthAnchor = calendar.date(byAdding: .month, value: -1, to: monthAnchor) ?? monthAnchor
                } else {
                    year -= 1
                }
            } label: {
                Image(systemName: "chevron.left")
            }

            Spacer()

            Text(mode == .month ? monthAnchor.formatted(.dateTime.month(.wide).year()) : "\(year)")
                .font(.subheadline)
                .fontWeight(.medium)

            Spacer()

            Button {
                if mode == .month {
                    monthAnchor = calendar.date(byAdding: .month, value: 1, to: monthAnchor) ?? monthAnchor
                } else {
                    year += 1
                }
            } label: {
                Image(systemName: "chevron.right")
            }
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var recentNotes: some View {
        let notes = habit.checkInsList
            .filter { !$0.note.isEmpty }
            .sorted { $0.date > $1.date }
            .prefix(5)
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeading(text: "Recent notes")
                VStack(spacing: 0) {
                    ForEach(Array(notes)) { checkIn in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(checkIn.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(checkIn.note)
                                .font(.subheadline)
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if checkIn.id != notes.last?.id { Divider() }
                    }
                }
                .card()
            }
        }
    }
}

/// `Date` isn't `Identifiable`, and extending it globally just for one `.sheet(item:)` binding
/// would be a broad, retroactive conformance for a narrow need — this wrapper stays local instead.
struct IdentifiableDate: Identifiable {
    let date: Date
    var id: TimeInterval { date.timeIntervalSinceReferenceDate }

    init(_ date: Date) { self.date = date }
}
