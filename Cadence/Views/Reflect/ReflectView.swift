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
                    // Header with date and history link
                    HStack(alignment: .center, spacing: 12) {
                        Text(dateHeader)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                        Spacer()
                        NavigationLink {
                            ReflectionHistoryView()
                        } label: {
                            Text("HISTORY")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .tracking(0.8)
                                .foregroundStyle(Theme.accent)
                        }
                    }

                    // Quote section - serif 26, prominent
                    let quote = QuoteLibrary.daily()
                    VStack(alignment: .leading, spacing: 12) {
                        Text(quote.text)
                            .font(.system(size: 26, weight: .regular, design: .default))
                            .foregroundStyle(.primary)
                            .lineSpacing(2)
                        Text(quote.author.uppercased())
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .tracking(1.4)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Session rows - hairline separated with status dots
                    sessionRows

                    // Derived block and analysis
                    if eveningDone { analysisSection }

                    // Weekly trends and stats, computed entirely on device
                    if !trends.weeklyCompletion.isEmpty { weeklyCompletionSection }
                    statsRow
                }
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
            .background(Theme.canvas)
        }
        .sheet(isPresented: $showQuotes) { QuotesView() }
        .sheet(item: $editing) { reflection in
            ReflectionEntryView(reflection: reflection) {
                if reflection.kind == .evening { analyze(reflection) }
            }
        }
        .sheet(item: $viewing) { ReflectionDetailView(reflection: $0) }
    }

    private var dateHeader: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM · h:mm a"
        return formatter.string(from: Date()).uppercased()
    }

    private var sessionRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach([ReflectionKind.morning, ReflectionKind.evening], id: \.self) { kind in
                let entry = today(kind)
                let done = entry?.hasContent == true
                Button(action: {
                    if done, let entry {
                        viewing = entry
                    } else {
                        editing = entry ?? make(kind)
                    }
                }) {
                    HStack(alignment: .center, spacing: 10) {
                        Circle()
                            .fill(done ? Theme.moss : Color.clear)
                            .stroke(done ? Color.clear : Theme.moss, lineWidth: done ? 0 : 1.5)
                            .frame(width: 8, height: 8)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.title)
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                            Text(done ? entry?.summaryChips.first ?? "Done" : kind.invitation)
                                .font(.system(size: 13, weight: .regular, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        if done {
                            Text("DONE")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .tracking(0.8)
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 20, height: 20)
                        }
                    }
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                if kind == .morning {
                    Divider()
                        .overlay(Color.primary.opacity(0.08))
                }
            }
        }
    }

    @ViewBuilder
    private var analysisSection: some View {
        if let entry = today(.evening) {
            VStack(alignment: .leading, spacing: 14) {
                // Derived block
                HStack(alignment: .center, spacing: 8) {
                    Circle()
                        .fill(Theme.moss)
                        .frame(width: 6, height: 6)
                    Text("COUNTED ON THIS DEVICE")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(Theme.moss)
                }

                // Analysis sections
                if entry.hasAnalysis {
                    section("Today's snapshot", entry.snapshotText)
                    section("What went well", entry.wentWellText)
                    section("What we learned", entry.learnedText)
                    section("Tomorrow", entry.tomorrowText)

                    if entry.analysisWasLocal {
                        Text("Written on device. Add an API key in Settings for a fuller read.")
                            .font(.system(size: 12, weight: .regular, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                }

                if let analysisError {
                    Text(analysisError)
                        .font(.system(size: 13, weight: .regular, design: .rounded))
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

    // MARK: - Trends

    /// Computed synchronously from the on-device archive — same computation `analyze` uses,
    /// just read here without sending anything anywhere.
    private var trends: ReflectionTrends {
        ReflectionTrends.build(
            reflections: reflections.filter(\.hasContent),
            tasks: tasks,
            profile: ProductivityProfile.build(from: tasks)
        )
    }

    private var weeklyCompletionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("WEEKLY COMPLETION")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 0) {
                let weeks = trends.weeklyCompletion.suffix(3)
                ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                    let isCurrent = index == weeks.count - 1
                    HStack(spacing: 12) {
                        Text(Format.weekLabel(week.weekStart).uppercased())
                            .font(.system(size: 10, weight: isCurrent ? .bold : .regular, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .leading)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Theme.moss.opacity(isCurrent ? 1 : 0.5 + 0.22 * Double(index) / Double(max(1, weeks.count - 1))))
                                    .frame(width: geo.size.width * week.rate)
                            }
                        }
                        .frame(height: 8)

                        Text("\(Int((week.rate * 100).rounded()))%")
                            .font(.system(size: 11, weight: isCurrent ? .bold : .regular, design: .monospaced))
                            .foregroundStyle(isCurrent ? .primary : .secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                    .padding(.vertical, 8)

                    if index < weeks.count - 1 {
                        Divider().overlay(Color.primary.opacity(0.06))
                    }
                }
            }
        }
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            statItem(value: "\(trends.streak)", label: "DAY STREAK")
            Spacer()
            statItem(value: "\(trends.reflectionCount)", label: "ENTRIES")
            Spacer()
            driftStatItem
        }
    }

    private func statItem(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Text(label)
                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    /// Styled separately from `statItem` because an em-dash placeholder in the same bold/primary
    /// treatment as a real percentage reads as a rendering glitch, not an intentional empty state.
    private var driftStatItem: some View {
        let isPlaceholder = driftLabel == "—"
        return VStack(alignment: .leading, spacing: 3) {
            Text(driftLabel)
                .font(.system(size: isPlaceholder ? 15 : 18, weight: isPlaceholder ? .regular : .bold, design: .rounded))
                .foregroundStyle(isPlaceholder ? .tertiary : .primary)
            Text("ESTIMATE DRIFT")
                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    private var driftLabel: String {
        let completed = tasks.filter { $0.status == .completed && $0.actualMinutes > 0 && $0.estimatedMinutes > 0 }
        guard completed.count >= 3 else { return "—" }

        let ratios: [Double] = completed.map { task in
            let actual = Double(task.actualMinutes)
            let estimated = Double(task.estimatedMinutes)
            return actual / estimated
        }
        let averageRatio: Double = ratios.reduce(0, +) / Double(ratios.count)
        let percent: Int = Int((averageRatio - 1) * 100)

        if percent == 0 { return "on target" }
        return percent > 0 ? "+\(percent)%" : "\(percent)%"
    }

    @ViewBuilder
    private func section(_ title: String, _ body: String) -> some View {
        if !body.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Text(body)
                    .font(.system(size: 15, weight: .regular, design: .default))
                    .lineSpacing(1)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
            let trends = ReflectionTrends.build(
                reflections: reflections.filter(\.hasContent),
                tasks: tasks,
                profile: profile
            )

            // The reflection-sharing toggle governs any model seeing today's journal text at
            // all, on-device or not — not just whether it crosses the network.
            let sharingAllowed = preferences.aiEnabled && preferences.shareReflectionsWithAI
            let key = sharingAllowed ? APIKeyStore.load() : ""
            let analyzer = ReflectionAnalyzer(client: key.isEmpty ? nil : AIClient(apiKey: key), aiEnabled: sharingAllowed)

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
