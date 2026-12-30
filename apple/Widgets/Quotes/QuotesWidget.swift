import FloridaKit
import SwiftUI
import WidgetKit

struct QuotesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Quotes", provider: QuoteProvider()) { entry in
            Group {
                if let quote = entry.quote {
                    QuoteWidgetView(quote: quote)
                } else {
                    Text("No quotes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.horizontal, QuoteWidgetView.horizontalInset)
                }
            }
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
    let quote: WidgetQuote?
}

private struct QuoteProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuoteEntry {
        QuoteEntry(date: .now, quote: WidgetQuote.bundled.first)
    }

    func getSnapshot(in context: Context, completion: @escaping (QuoteEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries(at: .now)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuoteEntry>) -> Void) {
        let entries = entries(at: .now)
        completion(Timeline(entries: entries, policy: entries.count == 1 ? .never : .atEnd))
    }

    private func entries(at now: Date) -> [QuoteEntry] {
        let quotes = WidgetStore.quotes()
        guard !quotes.isEmpty else { return [QuoteEntry(date: now, quote: nil)] }
        return QuoteRotation.steps(from: now, quoteCount: quotes.count).map {
            QuoteEntry(date: $0.date, quote: quotes[$0.quoteIndex])
        }
    }
}

struct QuoteWidgetView: View {
    private struct LayoutOption: Hashable {
        let size: CGFloat
        let showsAuthor: Bool
    }

    static let minimumPointSize: CGFloat = 9
    static let horizontalInset: CGFloat = 2
    private static let pointSizes: [CGFloat] = [18, 17, 16, 15, 14, 13, 12, 11, 10.5, 10, 9.5, minimumPointSize]
    private static let layouts = pointSizes.filter { $0 >= 12 }.map { LayoutOption(size: $0, showsAuthor: true) }
        + pointSizes.map { LayoutOption(size: $0, showsAuthor: false) }

    let quote: WidgetQuote

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach(Self.layouts, id: \.self) { option in
                QuoteWidgetText(quote: quote, pointSize: option.size, showsAuthor: option.showsAuthor)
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
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: quote.text)
                .font(.system(size: pointSize, weight: .semibold, design: .serif).italic())
            if showsAuthor {
                Text(verbatim: "— \(quote.author)")
                    .font(.system(size: 8.5, weight: .semibold))
                    .opacity(0.82)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
