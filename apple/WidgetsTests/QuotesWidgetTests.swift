import FloridaKit
import SwiftUI
import XCTest

final class QuotesWidgetTests: XCTestCase {
    @MainActor
    func testCuratedQuotesFitDuoLockScreen() throws {
        let size = CGSize(width: 143, height: 59.67)
        let quotes = WidgetQuote.bundled
        let view = VStack(spacing: 6) {
            ForEach(quotes.indices, id: \.self) { index in
                QuoteWidgetView(quote: quotes[index])
                    .frame(width: size.width, height: size.height)
                    .foregroundStyle(Color(red: 0.73, green: 0.86, blue: 0.82))
                    .background(Color(red: 0.26, green: 0.34, blue: 0.41))
            }
        }
        .background(Color(red: 0.12, green: 0.17, blue: 0.22))
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 4
        let image = try XCTUnwrap(renderer.uiImage)
        let attachment = XCTAttachment(image: image)
        attachment.name = "Quotes-Duo-143x59.67"
        attachment.lifetime = .keepAlways
        add(attachment)

        @MainActor func height(of text: QuoteWidgetText) -> CGFloat {
            let rendered = ImageRenderer(content: text)
            rendered.proposedSize = ProposedViewSize(
                width: size.width - 2 * QuoteWidgetView.horizontalInset, height: nil
            )
            var height: CGFloat = .infinity
            rendered.render { size, _ in height = size.height }
            return height
        }

        for quote in quotes {
            let text = QuoteWidgetText(quote: quote, pointSize: QuoteWidgetView.minimumPointSize, showsAuthor: false)
            XCTAssertLessThanOrEqual(height(of: text), size.height, quote.text)
        }
        let short = try XCTUnwrap(quotes.first { $0.author == "Richard Feynman" })
        XCTAssertLessThanOrEqual(height(of: QuoteWidgetText(quote: short, pointSize: 14, showsAuthor: true)), size.height)
    }
}
