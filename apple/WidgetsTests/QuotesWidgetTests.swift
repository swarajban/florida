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
                    .background(Color(white: 0.16))
            }
        }
        .background(Color(white: 0.07))
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 4
        let image = try XCTUnwrap(renderer.uiImage)
        let attachment = XCTAttachment(image: image)
        attachment.name = "Quotes-Duo-143x59.67"
        attachment.lifetime = .keepAlways
        add(attachment)

        for quote in quotes {
            let text = QuoteWidgetText(
                quote: quote, pointSize: QuoteWidgetView.minimumPointSize, showsAuthor: false
            )
            let rendered = ImageRenderer(content: text)
            rendered.proposedSize = ProposedViewSize(
                width: size.width - 2 * QuoteWidgetView.horizontalInset, height: nil
            )
            let untruncated = try XCTUnwrap(rendered.uiImage)
            XCTAssertLessThanOrEqual(untruncated.size.height, size.height, quote.text)
        }
    }
}
