import SwiftUI
import WidgetKit

struct QuoteEntry: TimelineEntry {
    let date: Date
    let quote: Quote
}

struct QuoteProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuoteEntry {
        QuoteEntry(date: Date(), quote: QuoteLibrary.all[0])
    }

    func getSnapshot(in context: Context, completion: @escaping (QuoteEntry) -> Void) {
        completion(QuoteEntry(date: Date(), quote: QuoteLibrary.daily()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuoteEntry>) -> Void) {
        let now = Date()
        let entry = QuoteEntry(date: now, quote: QuoteLibrary.daily(for: now))

        // The quote is stable for the calendar day, so the next refresh is exactly the next
        // midnight — no reason to wake the widget any sooner than that.
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)

        completion(Timeline(entries: [entry], policy: .after(midnight)))
    }
}

struct QuoteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CadenceQuote", provider: QuoteProvider()) { entry in
            QuoteWidgetView(quote: entry.quote)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Quote")
        .description("Today's line, right on the Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuoteWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let quote: Quote

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(quote.text)
                .font(family == .systemSmall ? .footnote : .subheadline)
                .fontWeight(.medium)
                .lineLimit(family == .systemSmall ? 5 : 4)
            Spacer(minLength: 0)
            Text(quote.author.uppercased())
                .font(.caption2)
                .fontWeight(.semibold)
                .kerning(0.8)
                .foregroundStyle(.secondary)
        }
        .fontDesign(.rounded)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: "cadence://reflect"))
    }
}

#Preview(as: .systemSmall) {
    QuoteWidget()
} timeline: {
    QuoteEntry(date: .now, quote: QuoteLibrary.all[0])
}
