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
        guard let token = text.split(whereSeparator: \.isWhitespace).first(where: {
            $0.lowercased().hasPrefix("http") && LaterItem.webURL(String($0)) != nil
        }) else { return nil }

        url = String(token)
        let before = TitleText.trimmingWhitespace(String(text[..<token.startIndex]))
        let after = TitleText.trimmingWhitespace(String(text[token.endIndex...]))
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
}
