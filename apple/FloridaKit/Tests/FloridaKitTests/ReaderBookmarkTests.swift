import FloridaKit
import Foundation
import Testing

@Suite struct ReaderBookmarkTests {
    @Test func restoresLegacyPositionsAndUpdatesOnReflowWithoutMarkingRead() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        var item = LaterItem(id: "story", url: "", canonicalUrl: "", title: "", site: "", kind: .article,
                             savedAt: now, source: .share, updatedAt: now)
        let bookmark = ReaderBookmark(id: item.id, defaults: defaults)
        func status() -> String {
            item.readingStatus(position: bookmark.position, percent: bookmark.percent, filtered: true)
        }
        #expect(status() == "Unread")
        defaults.set(40, forKey: "later-reader.position.story")
        #expect(status() == "Started")
        let pages = ReaderPages(starts: [0, 40, 85], length: 100)
        bookmark.save(position: try #require(bookmark.position), pages: pages, columns: 1)
        let reopened = ReaderBookmark(id: item.id, defaults: try #require(UserDefaults(suiteName: suite)))
        #expect(reopened.position == 40 && reopened.percent == 40)
        #expect(status() == "Started · 40%")
        item.apply(.read, at: now)
        #expect(status() == "Read")
        item.apply(.later, at: now)
        #expect(status() == "Started · 40%")
        item.apply(.archive, at: now)
        #expect(status() == "Archived · Started · 40%")
        item.apply(.later, at: now)
        bookmark.save(position: 40, pages: ReaderPages(starts: [0, 60], length: 100), columns: 2)
        #expect(status() == "Started · 100%")
        #expect(bookmark.position == 40)
        bookmark.save(position: 0, pages: pages, columns: 1)
        #expect(status() == "Started")
        bookmark.save(position: 0, pages: ReaderPages(starts: [0], length: 12), columns: 1)
        #expect(status() == "Started · 100%")
        #expect(item.status == .queue)
        item.kind = .video
        #expect(status() == "Queue")
    }
}
