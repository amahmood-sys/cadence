import SwiftUI

/// A finished entry, read back as a quiet document instead of a stack of cards: timestamp
/// eyebrow, a lowercase time-of-day title, then the questions with your answers underneath.
struct ReflectionDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let reflection: Reflection

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    header

                    ForEach(Array(reflection.answeredPrompts.enumerated()), id: \.offset) { _, prompt in
                        answer(prompt.question, prompt.answer)
                    }

                    if reflection.hasAnalysis {
                        Divider().padding(.vertical, 4)
                        readback
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 8)
                .padding(.bottom, 60)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(reflection.timestampLabel.uppercased())
                .font(.caption2)
                .fontWeight(.semibold)
                .kerning(1.1)
                .foregroundStyle(.tertiary)

            Text(reflection.timeOfDayTitle)
                .font(.largeTitle)
                .fontWeight(.bold)
        }
    }

    @ViewBuilder
    private func answer(_ question: String, _ text: String) -> some View {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(question)
                    .font(.headline)
                Text(text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var readback: some View {
        VStack(alignment: .leading, spacing: 26) {
            section("Today's snapshot", reflection.snapshotText)
            section("What went well", reflection.wentWellText)
            section("What we learned", reflection.learnedText)
            section("Tomorrow", reflection.tomorrowText)

            if reflection.analysisWasLocal {
                Text("Written on device.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ body: String) -> some View {
        if !body.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.headline)
                Text(body)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
