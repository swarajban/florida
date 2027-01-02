public enum ReaderOffsets: Sendable {
    case mac, phone

    public func shared(_ position: Int, in article: LaterArticle) -> Int {
        translate(position, in: article, from: self, to: .mac)
    }

    public func local(_ position: Int, in article: LaterArticle) -> Int {
        translate(position, in: article, from: .mac, to: self)
    }

    private var separator: String { self == .mac ? "   ·   " : "  ·  " }
    private var divider: String { self == .mac ? "⁂" : "·  ·  ·" }

    private func translate(_ position: Int, in article: LaterArticle, from: Self, to: Self) -> Int {
        guard from != to else { return position }
        var cursor = 0
        var delta = 0
        func replace(_ original: String, with replacement: String) -> Int? {
            let length = original.utf16.count
            let target = replacement.utf16.count
            if position < cursor + length {
                return cursor + delta + min(position - cursor, target - 1)
            }
            delta += target - length
            cursor += length
            return nil
        }
        if !article.title.isEmpty { cursor += article.title.utf16.count + 1 }
        if position < cursor { return position }
        let credit = [article.author, article.site].compactMap { $0 }.filter { !$0.isEmpty }
        if let first = credit.first {
            cursor += first.utf16.count
            if position < cursor { return position }
            if credit.count == 2 {
                if let result = replace(from.separator, with: to.separator) { return result }
                cursor += credit[1].utf16.count
            }
            cursor += 1
        }
        for block in article.blocks {
            if position < cursor { break }
            guard let kind = block.kind else { continue }
            if kind == .divider {
                if let result = replace(from.divider, with: to.divider) { return result }
                cursor += 1
            } else {
                let prefix = kind == .listItem ? (block.ordered == true ? "\(block.index ?? 1).\t" : "•\t") : ""
                let length = block.runs.reduce(prefix.utf16.count) { $0 + $1.text.utf16.count }
                if length > 0 { cursor += length + 1 }
            }
        }
        return position + delta
    }
}
