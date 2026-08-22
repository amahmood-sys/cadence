import SwiftUI

/// The day's quote, shown above the prompts to set a tone before writing.
struct DailyQuoteCard: View {
    let quote: Quote
    var onBrowse: () -> Void

    var body: some View {
        Button(action: onBrowse) {
            VStack(alignment: .leading, spacing: 12) {
                Text(quote.text)
                    .font(.title3)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Text(quote.author.uppercased())
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .kerning(1.1)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct QuotesView: View {
    @Environment(\.dismiss) private var dismiss

    private let today = QuoteLibrary.daily()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("TODAY")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .kerning(1.1)
                            .foregroundStyle(.tertiary)
                        DailyQuoteCard(quote: today) {}
                            .allowsHitTesting(false)
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        SectionHeading(text: "All quotes")
                        ForEach(QuoteLibrary.all) { quote in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(quote.text)
                                    .font(.body)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(quote.author)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if quote.id != QuoteLibrary.all.last?.id {
                                Divider()
                            }
                        }
                    }
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 60)
            }
            .background(Theme.canvas)
            .navigationTitle("Quotes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
