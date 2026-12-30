import FloridaKit
import SwiftUI
import UIKit
import XCTest

final class QuotesWidgetTests: XCTestCase {
    private struct Style {
        let label: String
        let name: String
        let typography: QuoteTypography
    }

    private let widgetSize = CGSize(width: 143, height: 59.67)
    private let ink = Color(red: 0.73, green: 0.86, blue: 0.82)
    private let tile = Color(red: 0.26, green: 0.34, blue: 0.41)
    private let canvas = Color(red: 0.12, green: 0.17, blue: 0.22)

    @MainActor
    func testCuratedQuotesFitDuoLockScreen() throws {
        let quotes = WidgetQuote.bundled
        let choices: [[Style]] = [
            [
                Style(label: "A", name: "New York Semibold Italic", typography: .init(face: .newYork)),
                Style(label: "A", name: "New York Semibold Italic", typography: .init(face: .newYork, tracking: -0.15, lineSpacing: -0.4)),
                Style(label: "A", name: "Baskerville Semibold Italic", typography: .init(face: .custom("Baskerville-SemiBoldItalic"), tracking: -0.1)),
                Style(label: "A", name: "Times New Roman Bold Italic", typography: .init(face: .custom("TimesNewRomanPS-BoldItalic"), tracking: -0.18)),
            ],
            [
                Style(label: "B", name: "Avenir Next Condensed Bold", typography: .init(face: .custom("AvenirNextCondensed-Bold"))),
                Style(label: "B", name: "Helvetica Neue Condensed Bold", typography: .init(face: .custom("HelveticaNeue-CondensedBold"), tracking: -0.1)),
            ],
            [
                Style(label: "C", name: "American Typewriter", typography: .init(face: .custom("AmericanTypewriter"))),
                Style(label: "C", name: "American Typewriter", typography: .init(face: .custom("AmericanTypewriter"), tracking: -0.18, lineSpacing: -0.4)),
                Style(label: "C", name: "American Typewriter Condensed", typography: .init(face: .custom("AmericanTypewriter-Condensed"))),
                Style(label: "C", name: "Courier New Bold", typography: .init(face: .custom("CourierNewPS-BoldMT"), tracking: -0.35, lineSpacing: -0.55)),
            ],
            [
                Style(label: "D", name: "SF Rounded Heavy", typography: .init(face: .rounded)),
                Style(label: "D", name: "SF Rounded Heavy", typography: .init(face: .rounded, tracking: -0.18, lineSpacing: -0.45)),
                Style(label: "D", name: "SF Rounded Heavy", typography: .init(face: .rounded, tracking: -0.28, lineSpacing: -0.75)),
                Style(label: "D", name: "Gill Sans Semibold", typography: .init(face: .custom("GillSans-SemiBold"), tracking: -0.12)),
                Style(label: "D", name: "Trebuchet Bold", typography: .init(face: .custom("TrebuchetMS-Bold"), tracking: -0.22, lineSpacing: -0.5)),
            ],
        ]

        var selected: [Style] = []
        var notes: [String] = []
        for options in choices {
            let style = try XCTUnwrap(options.first { style in
                let available = isAvailable(style.typography.face)
                let heights = available ? quotes.map {
                    height(of: $0, in: style, pointSize: QuoteWidgetView.minimumPointSize, author: false)
                } : []
                notes.append("\(style.label) \(style.name) \(style.typography) :: min heights \(heights)")
                return available && heights.allSatisfy { $0 <= widgetSize.height }
            }, "No supported \(options[0].label) style fit all seven quotes: \(notes.joined(separator: "\n"))")
            selected.append(style)
            let streams = [[0, 1, 3, 4, 5], [2, 6, 1, 5, 4], [3, 5, 2, 1, 6]].map { order in
                order.map { quotes[$0].text }.joined(separator: " ")
            }
            let capacities = streams.map { capacity(of: $0, in: style) }
            let hardCap = max(quotes[0].text.count, (capacities.min() ?? 0) / 5 * 5)
            let settings = quotes.prefix(2).map { quote in
                let authorSize = QuoteWidgetView.pointSizes.first {
                    $0 >= 12 && height(of: quote, in: style, pointSize: $0, author: true) <= widgetSize.height
                }
                let quoteSize = QuoteWidgetView.pointSizes.first {
                    height(of: quote, in: style, pointSize: $0, author: false) <= widgetSize.height
                }
                return "\(quote.author): \(authorSize ?? quoteSize ?? 0) pt, author \(authorSize != nil)"
            }
            notes.append("\(style.label) CHOSEN \(style.name) :: capacities \(capacities), suggested cap \(hardCap); \(settings)")
        }

        let measurements = XCTAttachment(string: notes.joined(separator: "\n"))
        measurements.name = "Quotes-Styles-Measurements"
        measurements.lifetime = .keepAlways
        add(measurements)

        let view = poster(for: selected, quotes: Array(quotes.prefix(2)))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 4
        let image = try XCTUnwrap(renderer.uiImage)
        let preview = XCTAttachment(image: image)
        preview.name = "Quotes-Styles-Duo"
        preview.lifetime = .keepAlways
        add(preview)
    }

    @MainActor
    private func poster(for styles: [Style], quotes: [WidgetQuote]) -> some View {
        let ink = self.ink
        let tile = self.tile
        let canvas = self.canvas
        let widgetSize = self.widgetSize
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Florida / Quotes")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text("LOCK SCREEN   143 × 59.67 PT")
                    .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                    .tracking(0.4)
                    .foregroundStyle(ink.opacity(0.8))
            }
            ForEach(styles.indices, id: \.self) { index in
                let style = styles[index]
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(style.label)
                            .font(.system(size: 9, weight: .heavy, design: .monospaced))
                            .foregroundStyle(canvas)
                            .frame(width: 14, height: 14)
                            .background(ink, in: RoundedRectangle(cornerRadius: 3))
                        Text(style.name)
                            .font(.system(size: 7.8, weight: .semibold))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                    }
                    ForEach(quotes.indices, id: \.self) { index in
                        QuoteWidgetView(quote: quotes[index], typography: style.typography, ink: ink)
                            .frame(width: widgetSize.width, height: widgetSize.height)
                            .background(tile, in: RoundedRectangle(cornerRadius: 3))
                    }
                }
            }
        }
        .padding(9)
        .background(canvas)
        .environment(\.colorScheme, .dark)
    }

    @MainActor
    private func height(of quote: WidgetQuote, in style: Style, pointSize: CGFloat, author: Bool) -> CGFloat {
        let renderer = ImageRenderer(content: QuoteWidgetText(
            quote: quote, pointSize: pointSize, showsAuthor: author, typography: style.typography, ink: nil
        ))
        renderer.proposedSize = ProposedViewSize(
            width: widgetSize.width - 2 * QuoteWidgetView.horizontalInset, height: nil
        )
        var height: CGFloat = .infinity
        renderer.render { size, _ in height = size.height }
        return height
    }

    @MainActor
    private func capacity(of stream: String, in style: Style) -> Int {
        let words = stream.split(separator: " ")
        var low = 0
        var high = words.count
        while low < high {
            let count = (low + high + 1) / 2
            let quote = WidgetQuote(text: words.prefix(count).joined(separator: " "), author: "")
            if height(of: quote, in: style, pointSize: QuoteWidgetView.minimumPointSize, author: false) <= widgetSize.height {
                low = count
            } else {
                high = count - 1
            }
        }
        return words.prefix(low).joined(separator: " ").count
    }

    @MainActor
    private func isAvailable(_ face: QuoteTypography.Face) -> Bool {
        if case .custom(let name) = face {
            return UIFont(name: name, size: 9) != nil
        }
        return true
    }
}
