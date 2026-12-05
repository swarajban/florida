import FloridaCore
import Testing

struct QuickAddLinkTests {
    @Test func urlAloneDefaultsToLater() throws {
        let link = try #require(QuickAddLink(in: " https://example.com/story?ref=feed#intro\n"))
        #expect(link.url == "https://example.com/story?ref=feed#intro")
        #expect(link.title == nil)
        #expect(link.defaultDestination == .later)
        #expect(link.laterKind == .article)
    }

    @Test func wordsAroundLinkBecomeItsTitle() throws {
        let link = try #require(QuickAddLink(in: "Watch https://youtu.be/example this weekend"))
        #expect(link.url == "https://youtu.be/example")
        #expect(link.title == "Watch this weekend")
        #expect(link.defaultDestination == .later)
        #expect(link.laterKind == .video)
    }

    @Test func referenceLinkDefaultsToTaskButCanBeSavedAsOther() throws {
        let link = try #require(QuickAddLink(in: "Review https://docs.google.com/document/d/example"))
        #expect(link.title == "Review")
        #expect(link.defaultDestination == .task)
        #expect(link.laterKind == .other)
    }

    @Test(arguments: ["Pick up groceries", "Email mailto:person@example.com",
                      "ftp://example.com/file", "file:///tmp/story", "http://", "example.com"])
    func nonWebLinksAndPlainTextAreIgnored(_ text: String) {
        #expect(QuickAddLink(in: text) == nil)
    }

    @Test func titleFitsLocalStoreLimitInUTF16() throws {
        let text = String(repeating: "🙂", count: 130)
        let link = try #require(QuickAddLink(in: "\(text) https://example.com/story"))
        #expect(link.title == String(text.prefix(100)))
    }
}
