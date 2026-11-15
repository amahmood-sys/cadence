import SwiftUI
import SwiftData

struct ReflectView: View {
    @Environment(\.modelContext) private var context
    @Query private var tasks: [TaskItem]
    @Query(sort: \Reflection.date, order: .reverse) private var reflections: [Reflection]
    @Query private var preferenceRecords: [Preferences]

    @State private var isAnalyzing = false
    @State private var analysisError: String?
    @State private var editing: Reflection?
    @State private var viewing: Reflection?

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    /// The day being reflected on. Rolls over at 4am, not midnight: an evening entry written
    /// at 12:30 is about the day that just ended, not the empty one that just began.
    private var reflectionDay: Date { Date().addingTimeInterval(-Self.dayRolloverHour * 3600) }
    private static let dayRolloverHour: TimeInterval = 4

    private func today(_ kind: ReflectionKind) -> Reflection? {
        reflections.first { Calendar.current.isDate($0.date, inSameDayAs: reflectionDay) && $0.kind == kind }
    }

    private var eveningDone: Bool { today(.evening)?.hasContent == true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reflectionDay.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text("Reflect")
                                .font(.title)
                                .fontWeight(.bold)
                        }
                        Spacer()
                        NavigationLink {
                            ReflectionHistoryView()
                        } label: {
                            Text("History")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(minHeight: 44)
                        }
                    }

                    let quote = QuoteLibrary.daily()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("“\(quote.text)”")
                            .font(.body)
                            .lineSpacing(4)
                            .foregroundStyle(.primary.opacity(0.85))
                        Text(quote.author)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 28)

                    sessionRows
                        .padding(.top, 36)

                    if eveningDone { analysisSection.padding(.top, 28) }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
            }
            // Clears the tab bar; this tab has no floating + (it's for writing).
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 100) }
            .background(Theme.canvas)
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(item: $editing) { reflection in
            ReflectionEntryView(reflection: reflection) {
                if reflection.kind == .evening { analyze(reflection) }
            }
        }
        .sheet(item: $viewing) { ReflectionDetailView(reflection: $0) }
    }

    /// The check-in that fits the time of day leads; the other sits below it as a quiet row.
    private var sessionRows: some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let evening = hour >= 15 || hour < Int(Self.dayRolloverHour)
        let kinds: [ReflectionKind] = evening ? [.evening, .morning] : [.morning, .evening]
        return VStack(spacing: 12) {
            ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                let entry = today(kind)
                let done = entry?.hasContent == true
                let open = {
                    if done, let entry { viewing = entry } else { editing = entry ?? make(kind) }
                }
                if index == 0 && !done {
                    leadCard(kind, open: open)
                } else {
                    quietRow(kind, entry: entry, done: done, open: open)
                }
            }
        }
    }

    private func leadCard(_ kind: ReflectionKind, open: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.body.weight(.semibold))
                Text(kind.invitation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Button(action: open) {
                Text("Begin")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 16)
        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func quietRow(_ kind: ReflectionKind, entry: Reflection?, done: Bool, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Text(done ? (entry?.summaryChips.first ?? "Done") : kind.invitation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 22, height: 22)
                        .background(Theme.accent, in: Circle())
                        .frame(width: 44, height: 44)
                } else {
                    Text("Begin")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .frame(minHeight: 60)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var analysisSection: some View {
        if let entry = today(.evening) {
            VStack(alignment: .leading, spacing: 20) {
                if entry.hasAnalysis {
                    section("Today's snapshot", entry.snapshotText)
                    section("What went well", entry.wentWellText)
                    section("What we learned", entry.learnedText)
                    section("Tomorrow", entry.tomorrowText)

                    if entry.analysisWasLocal {
                        Text("Written on device, without AI. Turn on the AI layer in Settings for a fuller read.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if let analysisError {
                    Text(analysisError)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button {
                    analyze(entry)
                } label: {
                    if isAnalyzing {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Reading your day")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Text(entry.hasAnalysis ? "Read my day again" : "Read my day")
                            .frame(maxWidth: .infinity)
                    }
                }
                // Drawn by hand like the focus screen's buttons: `.borderedProminent` keeps a
                // white label, unreadable on light dark-mode accents and gone on Black & White.
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .tint(Theme.onAccent)
                .frame(minHeight: 50)
                .background(Theme.accent, in: Capsule())
                .buttonStyle(.plain)
                .disabled(isAnalyzing)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ body: String) -> some View {
        if !body.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(body)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Actions

    private func make(_ kind: ReflectionKind) -> Reflection {
        let entry = Reflection(date: reflectionDay, kind: kind)
        entry.createdAt = Date()
        context.insert(entry)
        try? context.save()
        return entry
    }

    private func analyze(_ reflection: Reflection) {
        guard reflection.hasContent else { return }
        isAnalyzing = true
        analysisError = nil

        Task {
            defer { isAnalyzing = false }

            let summary = DaySummary.build(from: tasks, on: reflection.date)
            let profile = ProductivityProfile.build(from: tasks)
            let trends = ReflectionTrends.build(
                reflections: reflections.filter(\.hasContent),
                tasks: tasks,
                profile: profile
            )

            // The reflection-sharing toggle governs any model seeing today's journal text at
            // all, on-device or not — not just whether it crosses the network.
            let sharingAllowed = preferences.aiEnabled && preferences.shareReflectionsWithAI
            let analyzer = ReflectionAnalyzer(aiEnabled: sharingAllowed)

            let result = await analyzer.analyze(
                reflection: reflection,
                summary: summary,
                derivedTrends: trends.derivedStatements
            )

            reflection.snapshotText = result.snapshot
            reflection.wentWellText = result.wentWell
            reflection.learnedText = result.learned
            reflection.tomorrowText = result.tomorrow
            reflection.analysisGeneratedAt = Date()
            reflection.analysisWasLocal = result.wasLocal
            try? context.save()

            if let failure = result.failure {
                analysisError = failure
            } else if result.wasLocal, preferences.aiEnabled, !preferences.shareReflectionsWithAI {
                analysisError = "Journal text stayed on device. Allow sharing today's reflection in Settings to include it."
            }
        }
    }
}
