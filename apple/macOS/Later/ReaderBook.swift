import AppKit
import CoreText
import FloridaKit
import SwiftUI

enum BookPaper: String, CaseIterable {
    case white = "White", sepia = "Sepia", black = "Black"

    var background: NSColor {
        switch self {
        case .white: .white
        case .sepia: NSColor(srgbRed: 0.976, green: 0.944, blue: 0.875, alpha: 1)
        case .black: NSColor(white: 0.055, alpha: 1)
        }
    }

    var ink: NSColor {
        switch self {
        case .white: NSColor(white: 0.13, alpha: 1)
        case .sepia: NSColor(srgbRed: 0.225, green: 0.165, blue: 0.108, alpha: 1)
        case .black: NSColor(white: 0.9, alpha: 1)
        }
    }

    var accent: NSColor {
        self == .black ? NSColor(srgbRed: 0.92, green: 0.72, blue: 0.52, alpha: 1)
            : NSColor(srgbRed: 0.56, green: 0.25, blue: 0.115, alpha: 1)
    }
}

enum BookFace: String, CaseIterable {
    case literata = "Literata", georgia = "Georgia", helvetica = "Helvetica Neue"

    private static let register: Void = {
        for style in ["Regular", "Bold", "Italic", "BoldItalic"] {
            if let url = Bundle.main.url(forResource: "Literata-\(style)", withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()

    func font(_ size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        let family: String
        switch self {
        case .literata:
            _ = Self.register
            family = "Literata"
        case .georgia: family = "Georgia"
        case .helvetica: family = "HelveticaNeue"
        }
        let style = ["", "-Bold", "-Italic", "-BoldItalic"][(bold ? 1 : 0) + (italic ? 2 : 0)]
        let suffix = style.isEmpty && self == .literata ? "-Regular" : style
        return NSFont(name: family + suffix, size: size) ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }
}

struct BookFormat: Equatable {
    let spread: ReaderSpread
    let size: CGFloat
    let spacing: Int
    let face: BookFace
    let paper: BookPaper

    @MainActor func typeset(_ article: LaterArticle) -> NSTextStorage {
        let text = NSTextStorage()
        typealias Kind = LaterArticle.Block.Kind
        func paragraph(_ kind: Kind, _ string: String = "", runs: [LaterArticle.Run] = [],
                       level: Int = 0, credit: Bool = false) {
            let style = NSMutableParagraphStyle()
            let heading = kind == .heading
            let title = heading && level == 0
            style.lineSpacing = heading ? 1 : size * [0.13, 0.28, 0.43][max(0, min(spacing, 2))]
            style.paragraphSpacing = size * (credit ? 1.45 : heading ? 0.45 : 0.75)
            if heading && !title { style.paragraphSpacingBefore = size * 0.65 }
            if kind == .quote { style.firstLineHeadIndent = size; style.headIndent = size }
            if kind == .code { style.lineBreakMode = .byCharWrapping }
            if kind == .divider { style.alignment = .center }
            if kind == .listItem {
                style.headIndent = size * 1.6
                style.tabStops = [NSTextTab(textAlignment: .left, location: style.headIndent)]
            }
            let start = text.length
            func append(_ value: String, run: LaterArticle.Run? = nil) {
                guard !value.isEmpty else { return }
                let link = run?.href.flatMap { LaterItem.webURL($0) }
                let bold = heading || run?.bold == true
                let italic = kind == .quote || run?.italic == true
                let font: NSFont
                if credit {
                    font = .systemFont(ofSize: size * 0.73, weight: .medium)
                } else if kind == .code || run?.code == true {
                    font = .monospacedSystemFont(ofSize: size * 0.86, weight: bold ? .bold : .regular)
                } else {
                    let scale: CGFloat = heading ? [1.85, 1.44, 1.28, 1.12][min(3, level)] : 1
                    font = face.font(size * scale, bold: bold, italic: italic)
                }
                let muted = kind == .quote || kind == .divider
                var attributes: [NSAttributedString.Key: Any] = [
                    .font: font, .paragraphStyle: style,
                    .foregroundColor: credit || link != nil ? paper.accent : paper.ink.withAlphaComponent(muted ? 0.78 : 1)
                ]
                if let link {
                    attributes[.link] = link
                    attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                }
                text.append(NSAttributedString(string: value, attributes: attributes))
            }
            append(string)
            for run in runs { append(run.text, run: run) }
            if text.length > start { append("\n") }
        }
        text.beginEditing()
        paragraph(.heading, article.title)
        let byline = [article.author, article.site].compactMap { $0 }.filter { !$0.isEmpty }
        paragraph(.paragraph, byline.joined(separator: "   ·   "), credit: true)
        for block in article.blocks {
            guard let kind = block.kind else { continue }
            if kind == .divider { paragraph(.divider, "⁂"); continue }
            let prefix = kind == .listItem ? (block.ordered == true ? "\(block.index ?? 1).\t" : "•\t") : ""
            paragraph(kind, prefix, runs: block.runs, level: max(1, block.level ?? 2))
        }
        if text.length > 0 { text.deleteCharacters(in: NSRange(location: text.length - 1, length: 1)) }
        text.endEditing()
        return text
    }
}

@MainActor final class ReaderBook {
    let format: BookFormat
    let pages: ReaderPages
    let text: NSTextStorage
    let manager = NSLayoutManager()
    let ranges: [NSRange]

    init(article: LaterArticle, format: BookFormat) {
        self.format = format
        text = format.typeset(article)
        text.addLayoutManager(manager)
        var starts: [Int] = []
        var ranges: [NSRange] = []
        var end = 0
        while end < manager.numberOfGlyphs {
            let container = NSTextContainer(size: format.spread.pageSize)
            container.lineFragmentPadding = 0
            manager.addTextContainer(container)
            let range = manager.glyphRange(for: container)
            guard NSMaxRange(range) > end else { break }
            ranges.append(range)
            starts.append(manager.characterIndexForGlyph(at: range.location))
            end = NSMaxRange(range)
        }
        self.ranges = ranges
        pages = ReaderPages(starts: starts, length: text.length)
    }
}

struct BookPage: NSViewRepresentable {
    let book: ReaderBook
    let index: Int

    func makeNSView(context: Context) -> Page { Page() }

    func updateNSView(_ view: Page, context: Context) {
        view.book = book
        view.index = index
        view.needsDisplay = true
        view.window?.invalidateCursorRects(for: view)
        let range = book.manager.characterRange(forGlyphRange: book.ranges[index], actualGlyphRange: nil)
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.staticText)
        view.setAccessibilityValue(book.text.attributedSubstring(from: range).string)
    }

    final class Page: NSView {
        var book: ReaderBook?
        var index = 0
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            guard let book else { return }
            book.manager.drawGlyphs(forGlyphRange: book.ranges[index], at: .zero)
        }

        override func resetCursorRects() {
            guard let book else { return }
            let range = book.manager.characterRange(forGlyphRange: book.ranges[index], actualGlyphRange: nil)
            book.text.enumerateAttribute(.link, in: range) { value, characters, _ in
                guard value != nil else { return }
                let glyphs = book.manager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
                book.manager.enumerateEnclosingRects(forGlyphRange: glyphs,
                    withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                    in: book.manager.textContainers[index]) { rect, _ in
                        self.addCursorRect(rect, cursor: .pointingHand)
                    }
            }
        }

        override func mouseDown(with event: NSEvent) {
            guard let book else { return }
            let point = convert(event.locationInWindow, from: nil)
            let container = book.manager.textContainers[index]
            let glyph = book.manager.glyphIndex(for: point, in: container)
            guard NSLocationInRange(glyph, book.ranges[index]),
                  book.manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(point)
            else { return }
            let character = book.manager.characterIndexForGlyph(at: glyph)
            if let url = book.text.attribute(.link, at: character, effectiveRange: nil) as? URL {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
