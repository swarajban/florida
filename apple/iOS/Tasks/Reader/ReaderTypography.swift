import FloridaKit
import SwiftUI
import UIKit

enum ReaderFont: String, CaseIterable, Identifiable {
    case literata = "Literata", baskerville = "Baskerville", georgia = "Georgia", palatino = "Palatino"
    case helvetica = "Helvetica Neue", futura = "Futura", dyslexic = "OpenDyslexic"
    var id: Self { self }

    @MainActor func face(_ size: CGFloat, bold: Bool, italic: Bool) -> UIFont {
        let names: [String] = switch self {
        case .literata: ["Literata-Regular", "Literata-Bold", "Literata-Italic", "Literata-BoldItalic"]
        case .baskerville: ["Baskerville", "Baskerville-Bold", "Baskerville-Italic", "Baskerville-BoldItalic"]
        case .georgia: ["Georgia", "Georgia-Bold", "Georgia-Italic", "Georgia-BoldItalic"]
        case .palatino: ["Palatino-Roman", "Palatino-Bold", "Palatino-Italic", "Palatino-BoldItalic"]
        case .helvetica: ["HelveticaNeue", "HelveticaNeue-Bold", "HelveticaNeue-Italic", "HelveticaNeue-BoldItalic"]
        case .futura: ["Futura-Medium", "Futura-CondensedExtraBold", "Futura-MediumItalic", "Futura-MediumItalic"]
        case .dyslexic: ["OpenDyslexic-Regular", "OpenDyslexic-Bold", "OpenDyslexic-Italic", "OpenDyslexic-BoldItalic"]
        }
        return UIFont(name: names[(bold ? 1 : 0) + (italic ? 2 : 0)], size: size)
            ?? UIFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
    }
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case white = "White", sepia = "Sepia", black = "Black"
    var id: Self { self }
    var paper: UIColor {
        switch self {
        case .white: return .white
        case .sepia: return UIColor(red: 0.97, green: 0.93, blue: 0.85, alpha: 1)
        case .black: return UIColor(white: 0.055, alpha: 1)
        }
    }
    var ink: UIColor {
        switch self {
        case .white: return UIColor(white: 0.13, alpha: 1)
        case .sepia: return UIColor(red: 0.23, green: 0.17, blue: 0.12, alpha: 1)
        case .black: return UIColor(white: 0.91, alpha: 1)
        }
    }
    var link: UIColor {
        self == .black ? UIColor(red: 0.62, green: 0.78, blue: 1, alpha: 1)
            : UIColor(red: 0.16, green: 0.34, blue: 0.51, alpha: 1)
    }
}

struct ReaderTypography: Equatable {
    let font: ReaderFont
    let size: CGFloat
    let spacing: Int
    let theme: ReaderTheme

    @MainActor func text(for article: LaterArticle) -> NSAttributedString {
        let text = NSMutableAttributedString(string: "")
        func append(_ block: LaterArticle.Block.Kind, runs: [(String, Bool, Bool, Bool, String?)],
                    level: Int = 0, prefix: String = "", metadata: Bool = false) {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = size * [0.16, 0.28, 0.44][spacing]
            style.paragraphSpacing = size * (block == .heading ? 0.45 : 0.64)
            let pointSize = block == .heading ? size * [1.52, 1.32, 1.20, 1.08][min(3, max(0, level))]
                : metadata ? size * 0.73 : block == .code ? size * 0.88 : size
            if block == .divider { style.alignment = .center }
            if block == .quote { style.firstLineHeadIndent = 16; style.headIndent = 16 }
            if block == .listItem {
                style.headIndent = size * 1.8
                style.tabStops = [NSTextTab(textAlignment: .left, location: style.headIndent)]
            }
            if block == .code { style.lineBreakMode = .byCharWrapping }
            var lastAttributes: [NSAttributedString.Key: Any] = [:]
            let parts = prefix.isEmpty ? runs : [(prefix, false, false, false, nil)] + runs
            for (string, bold, italic, code, href) in parts where !string.isEmpty {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: code || block == .code
                        ? UIFont.monospacedSystemFont(ofSize: pointSize, weight: bold ? .bold : .regular)
                        : font.face(pointSize, bold: bold || block == .heading, italic: italic || block == .quote),
                    .foregroundColor: metadata || block == .quote || block == .divider
                        ? theme.ink.withAlphaComponent(0.75) : theme.ink,
                    .paragraphStyle: style,
                ]
                var linked = attrs
                if font == .futura, bold, italic, !code, block != .code { linked[.strokeWidth] = -3 }
                if let href, let url = LaterItem.webURL(href) {
                    linked[.link] = url
                    linked[.foregroundColor] = theme.link
                    linked[.underlineStyle] = NSUnderlineStyle.single.rawValue
                }
                text.append(NSAttributedString(string: string, attributes: linked))
                lastAttributes = attrs
            }
            if !lastAttributes.isEmpty { text.append(NSAttributedString(string: "\n", attributes: lastAttributes)) }
        }
        append(.heading, runs: [(article.title, false, false, false, nil)])
        let credit = [article.author, article.site].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
        append(.paragraph, runs: [(credit, false, false, false, nil)], metadata: true)
        for block in article.blocks {
            guard let kind = block.kind else { continue }
            let prefix = kind == .listItem ? (block.ordered == true ? "\(block.index ?? 1).\t" : "•\t") : ""
            let runs = kind == .divider ? [("·  ·  ·", false, false, false, nil)] : block.runs.map {
                ($0.text, $0.bold == true, $0.italic == true, $0.code == true, $0.href)
            }
            append(kind, runs: runs, level: max(1, block.level ?? 2), prefix: prefix)
        }
        if text.length > 0 { text.deleteCharacters(in: NSRange(location: text.length - 1, length: 1)) }
        return text
    }
}
