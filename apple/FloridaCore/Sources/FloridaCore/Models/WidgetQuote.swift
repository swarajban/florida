public struct WidgetQuote: Codable, Equatable, Sendable {
    public let text: String
    public let author: String

    public init(text: String, author: String) {
        self.text = text
        self.author = author
    }

    public static let bundled: [Self] = [
        Self(
            text: "If something is permitted by the laws of physics, then the only thing that can prevent it from being technologically possible is not knowing how.",
            author: "David Deutsch"
        ),
        Self(text: "What I cannot create, I do not understand.", author: "Richard Feynman"),
        Self(
            text: "The only way of discovering the limits of the possible is to venture a little way past them into the impossible.",
            author: "Arthur C. Clarke"
        ),
        Self(
            text: "We can only see a short distance ahead, but we can see plenty there that needs to be done.",
            author: "Alan Turing"
        ),
        Self(text: "The best way to predict the future is to invent it.", author: "Alan Kay"),
        Self(
            text: "Everything around you that you call life was made up by people that were no smarter than you.",
            author: "Steve Jobs"
        ),
        Self(text: "The important thing is not to stop questioning.", author: "Albert Einstein"),
    ]
}
