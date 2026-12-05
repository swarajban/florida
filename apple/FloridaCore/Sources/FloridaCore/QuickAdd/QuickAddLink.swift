import Foundation

public struct QuickAddLink: Equatable, Sendable {
    public enum Destination: String, Hashable, Sendable {
        case later = "Later"
        case task = "Task"
        case event = "Event"
    }

    public let url: String
    public let title: String?
    public let defaultDestination: Destination
    public let laterKind: LaterItem.Kind

    public init?(in text: String) {
        let body = QuickAddScanner.splitNotes(text).body
        guard let token = Self.webToken(in: body) else { return nil }

        url = String(token)
        let before = TitleText.trimmingWhitespace(String(body[..<token.startIndex]))
        let after = TitleText.trimmingWhitespace(String(body[token.endIndex...]))
        let words = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
        var bounded = String(words.prefix(200))
        while bounded.utf16.count > 200 { bounded.removeLast() }
        title = bounded.isEmpty ? nil : bounded
        switch LaterLinkClassifier.classify(url) {
        case .later(let kind):
            defaultDestination = .later
            laterKind = kind
        case .task:
            defaultDestination = .task
            laterKind = .other
        }
    }

    public static func insertingDrop(_ droppedText: String, into draft: String) -> String? {
        let droppedBody = QuickAddScanner.splitNotes(droppedText).body
        guard let dropped = webToken(in: droppedBody) else { return nil }
        let body = QuickAddScanner.splitNotes(draft).body
        if let existing = webToken(in: body) {
            return draft.replacingCharacters(in: existing.startIndex..<existing.endIndex, with: dropped)
        }
        return [
            body.trimmingCharacters(in: .whitespacesAndNewlines),
            droppedBody.trimmingCharacters(in: .whitespacesAndNewlines),
            String(draft[body.endIndex...]),
        ].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func webToken(in body: Substring) -> Substring? {
        body.split(whereSeparator: \.isWhitespace).first(where: {
            $0.prefix(4).lowercased() == "http" && LaterItem.webURL(String($0)) != nil
        })
    }
}
