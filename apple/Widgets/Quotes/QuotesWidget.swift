import FloridaKit
import SwiftUI
import WidgetKit

struct WidgetQuote {
    let text: String
    let author: String

    static let curated: [Self] = [
        .init(
            text: "If something is permitted by the laws of physics, then the only thing that can prevent it from being technologically possible is not knowing how.",
            author: "David Deutsch"
        ),
    ]
}

struct QuotesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Quotes", provider: QuoteProvider()) { entry in
            QuoteWidgetView(quote: entry.quote)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Quotes")
        .description("A curated quote for your Lock Screen.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

private struct QuoteEntry: TimelineEntry {
    let date: Date
    let quote: WidgetQuote
}

private struct QuoteProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuoteEntry {
        QuoteEntry(date: .now, quote: WidgetQuote.curated[0])
    }

    func getSnapshot(in context: Context, completion: @escaping (QuoteEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuoteEntry>) -> Void) {
        let quotes = WidgetQuote.curated
        let entries = QuoteRotation.steps(from: .now, quoteCount: quotes.count).map {
            QuoteEntry(date: $0.date, quote: quotes[$0.quoteIndex])
        }
        completion(Timeline(entries: entries, policy: entries.count == 1 ? .never : .atEnd))
    }
}

struct QuoteWidgetView: View {
    static let minimumPointSize: CGFloat = 9
    static let horizontalInset: CGFloat = 2
    private static let pointSizes: [CGFloat] = [18, 17, 16, 15, 14, 13, 12, 11, 10.5, 10, 9.5, minimumPointSize]

    let quote: WidgetQuote

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach(Self.pointSizes, id: \.self) { size in
                QuoteWidgetText(quote: quote, pointSize: size, showsAuthor: true)
                QuoteWidgetText(quote: quote, pointSize: size, showsAuthor: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, Self.horizontalInset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(quote.text) — \(quote.author)"))
    }
}

struct QuoteWidgetText: View {
    let quote: WidgetQuote
    let pointSize: CGFloat
    let showsAuthor: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: quote.text)
                .font(.system(size: pointSize, weight: .medium))
                .foregroundStyle(.primary)
            if showsAuthor {
                Text(verbatim: quote.author)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
