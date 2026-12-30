import FloridaKit
import SwiftUI
import UIKit

@MainActor
final class ReaderLayout {
    struct Metrics: Equatable {
        let viewport: CGSize
        let margins: Int
        let type: ReaderTypography

        var columns: Int { viewport.width >= 760 && viewport.width > viewport.height ? 2 : 1 }
        var gutter: CGFloat { 42 }
        var top: CGFloat { 58 }
        var measure: CGSize {
            let inset = min(viewport.width / 5, [CGFloat(20), 38, 56][margins])
            let width = (viewport.width - 2 * inset - CGFloat(columns - 1) * gutter) / CGFloat(columns)
            return CGSize(width: max(1, floor(min(width, 515))), height: max(1, floor(viewport.height - top - 48)))
        }
    }

    let metrics: Metrics
    let positions: ReaderPages
    let text: NSTextStorage
    let manager = NSLayoutManager()
    let glyphs: [NSRange]

    init(article: LaterArticle, metrics: Metrics) {
        self.metrics = metrics
        text = NSTextStorage(attributedString: metrics.type.text(for: article))
        text.addLayoutManager(manager)
        var starts: [Int] = []
        var ranges: [NSRange] = []
        var end = 0
        while end < manager.numberOfGlyphs {
            let container = NSTextContainer(size: metrics.measure)
            container.lineFragmentPadding = 0
            manager.addTextContainer(container)
            let range = manager.glyphRange(for: container)
            guard NSMaxRange(range) > end else { break }
            ranges.append(range)
            starts.append(manager.characterIndexForGlyph(at: range.location))
            end = NSMaxRange(range)
        }
        glyphs = ranges
        positions = ReaderPages(starts: starts, length: text.length)
    }

    func frame(column: Int) -> CGRect {
        let size = metrics.measure
        let width = size.width * CGFloat(metrics.columns) + metrics.gutter * CGFloat(metrics.columns - 1)
        let x = (metrics.viewport.width - width) / 2 + CGFloat(column) * (size.width + metrics.gutter)
        return CGRect(origin: CGPoint(x: x, y: metrics.top), size: size)
    }
}

struct ReaderPaper: UIViewRepresentable {
    let layout: ReaderLayout
    let spread: Range<Int>
    let turn: (Int) -> Bool
    let toggleControls: () -> Void
    let openLink: (URL) -> Void

    func makeUIView(context: Context) -> Canvas { Canvas() }

    func updateUIView(_ canvas: Canvas, context: Context) {
        let changed = canvas.layout !== layout || canvas.spread != spread
        canvas.layout = layout
        canvas.spread = spread
        canvas.turn = turn
        canvas.toggleControls = toggleControls
        canvas.openLink = openLink
        if changed { canvas.updatePages() }
    }

    final class Canvas: UIView {
        var layout: ReaderLayout?
        var spread: Range<Int> = 0..<0
        var turn: ((Int) -> Bool)?
        var toggleControls: (() -> Void)?
        var openLink: ((URL) -> Void)?

        init() {
            super.init(frame: .zero)
            isOpaque = false
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
            for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
                let recognizer = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
                recognizer.direction = direction
                addGestureRecognizer(recognizer)
            }
        }

        required init?(coder: NSCoder) { return nil }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            guard let metrics = layout?.metrics else { return false }
            return point.y >= metrics.top && point.y < metrics.top + metrics.measure.height
                && super.point(inside: point, with: event)
        }

        func updatePages() {
            setNeedsDisplay()
            guard let layout else { return }
            accessibilityElements = spread.enumerated().map { column, page in
                let element = UIAccessibilityElement(accessibilityContainer: self)
                let range = layout.manager.characterRange(forGlyphRange: layout.glyphs[page], actualGlyphRange: nil)
                let source = layout.text.string as NSString
                element.accessibilityLabel = source.substring(with: range)
                element.accessibilityTraits = .staticText
                element.accessibilityFrameInContainerSpace = layout.frame(column: column)
                var actions = [
                    UIAccessibilityCustomAction(name: "Next page") { [weak self] _ in self?.turn?(1) ?? false },
                    UIAccessibilityCustomAction(name: "Previous page") { [weak self] _ in self?.turn?(-1) ?? false },
                    UIAccessibilityCustomAction(name: "Show or hide controls") { [weak self] _ in self?.toggleControls?(); return true },
                ]
                layout.text.enumerateAttribute(.link, in: range) { value, linkRange, _ in
                    guard let url = value as? URL else { return }
                    actions.append(UIAccessibilityCustomAction(name: "Open link: \(source.substring(with: linkRange))") {
                        [weak self] _ in self?.openLink?(url); return true
                    })
                }
                element.accessibilityCustomActions = actions
                return element
            }
        }

        override func draw(_ rect: CGRect) {
            guard let layout else { return }
            for (column, page) in spread.enumerated() {
                layout.manager.drawGlyphs(forGlyphRange: layout.glyphs[page], at: layout.frame(column: column).origin)
            }
        }

        override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
            switch direction {
            case .left, .next: return turn?(1) ?? false
            case .right, .previous: return turn?(-1) ?? false
            default: return false
            }
        }

        @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
            let point = recognizer.location(in: self)
            if let url = link(at: point) { openLink?(url); return }
            if point.x < bounds.width * 0.30 { _ = turn?(-1) }
            else if point.x > bounds.width * 0.70 { _ = turn?(1) }
            else { toggleControls?() }
        }

        @objc private func swiped(_ recognizer: UISwipeGestureRecognizer) {
            _ = turn?(recognizer.direction == .left ? 1 : -1)
        }

        private func link(at point: CGPoint) -> URL? {
            guard let layout else { return nil }
            for (column, page) in spread.enumerated() {
                let frame = layout.frame(column: column)
                guard frame.contains(point) else { continue }
                let local = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
                let container = layout.manager.textContainers[page]
                let glyph = layout.manager.glyphIndex(for: local, in: container)
                guard NSLocationInRange(glyph, layout.glyphs[page]),
                      layout.manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
                          .contains(local) else { return nil }
                let character = layout.manager.characterIndexForGlyph(at: glyph)
                return layout.text.attribute(.link, at: character, effectiveRange: nil) as? URL
            }
            return nil
        }
    }
}
