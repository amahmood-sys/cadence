import SwiftUI
import SwiftData

struct ReflectView: View {
    @Environment(\.modelContext) private var context
    @Query private var tasks: [TaskItem]
    @Query(sort: \Reflection.date, order: .reverse) private var reflections: [Reflection]
    @Query private var preferenceRecords: [Preferences]

    @State private var isAnalyzing = false
    @State private var analysisError: String?
    @State private var showQuotes = false
    @State private var editing: Reflection?
    @State private var viewing: Reflection?

    private var preferences: Preferences { preferenceRecords.first ?? Preferences() }

    private func today(_ kind: ReflectionKind) -> Reflection? {
        reflections.first { Calendar.current.isDateInToday($0.date) && $0.kind == kind }
    }

    private var eveningDone: Bool { today(.evening)?.hasContent == true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    DailyQuoteCard(quote: QuoteLibrary.daily()) { showQuotes = true }

                    HStack(alignment: .top, spacing: 12) {
                        sessionCard(.morning)
                        sessionCard(.evening)
                    }

                    if eveningDone { readback }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 40)
            }
            .background(Theme.canvas)
            .navigationTitle("Reflect")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showQuotes = true } label: {
                        Label("Quotes", systemImage: "quote.opening")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        ReflectionHistoryView()
                    } label: {
                        Label("History", systemImage: "clock.arrow.circlepath")
                    }
                }
                ToolbarItem(placement: .primaryAction) { SettingsButton() }
            }
        }
        .sheet(isPresented: $showQuotes) { QuotesView() }
        .sheet(item: $editing) { reflection in
            ReflectionEntryView(reflection: reflection) {
                if reflection.kind == .evening { analyze(reflection) }
            }
        }
        .sheet(item: $viewing) { ReflectionDetailView(reflection: $0) }
    }

    // MARK: - Session cards

    private func sessionCard(_ kind: ReflectionKind) -> some View {
        let entry = today(kind)
        let done = entry?.hasContent == true

        return Button {
            if done, let entry {
                viewing = entry
            } else {
                editing = entry ?? make(kind)
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: kind.symbol)
                        .font(.caption)
                    Text(kind.title)
                        .font(.caption)
                        .fontWeight(.medium)
                }
                .foregroundStyle(.secondary)

                Text(done ? "All set." : kind.invitation)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)

                if done, let entry {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(entry.summaryChips.prefix(2), id: \.self) { chip in
                            Text(chip)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Theme.canvas, in: Capsule())
                        }
                        if entry.summaryChips.count > 2 {
                            Text("+\(entry.summaryChips.count - 2) more")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                } else {
                    Text("Begin")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Theme.canvas, in: Capsule())
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
            .padding(16)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Read-back

    @ViewBuilder
    private var readback: some View {
        if let entry = today(.evening) {
            VStack(alignment: .leading, spacing: 14) {
                if entry.hasAnalysis {
                    section("Today's snapshot", entry.snapshotText, symbol: "sun.horizon")
                    section("What went well", entry.wentWellText, symbol: "hand.thumbsup")
                    section("What we learned", entry.learnedText, symbol: "lightbulb")
                    section("Tomorrow", entry.tomorrowText, symbol: "arrow.forward")

                    if entry.analysisWasLocal {
                        Text("Written on device. Add an API key in Settings for a fuller read.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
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
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isAnalyzing)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ body: String, symbol: String) -> some View {
        if !body.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: symbol)
                    .font(.footnote)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                Text(body)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    // MARK: - Actions

    private func make(_ kind: ReflectionKind) -> Reflection {
        let entry = Reflection(kind: kind)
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

            let summary = DaySummary.build(from: tasks, on: Date())
            let profile = ProductivityProfile.build(from: tasks)
            // Computed here, on device, from the full archive. Only these short derived
            // statements are eligible to be sent — never the entries they came from.
            let trends = ReflectionTrends.build(
                reflections: reflections.filter(\.hasContent),
                tasks: tasks,
                profile: profile
            )

            let key = preferences.aiEnabled && preferences.shareReflectionsWithAI ? APIKeyStore.load() : ""
            let analyzer = ReflectionAnalyzer(client: key.isEmpty ? nil : AIClient(apiKey: key))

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
            } else if preferences.aiEnabled, preferences.shareReflectionsWithAI, key.isEmpty {
                analysisError = "No API key saved on this device. Add one in Settings to turn on the AI layer."
            } else if result.wasLocal, preferences.aiEnabled, !preferences.shareReflectionsWithAI {
                analysisError = "Journal text stayed on device. Allow sharing today's reflection in Settings to include it."
            }
        }
    }
}
