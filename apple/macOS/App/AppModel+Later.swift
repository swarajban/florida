import AppKit
import FloridaKit
import Foundation

extension AppModel {
    func openLater(_ item: LaterItem) {
        guard item.kind == .article, let article = try? database?.laterArticle(id: item.id),
              article.isReadable else {
            if let url = item.openURL { NSWorkspace.shared.open(url) }
            return
        }
        guard readerWindow == nil, let screen = NSApp.keyWindow?.screen ?? mainWindow?.screen ?? NSScreen.main else { return }
        if catchUpDetailID != nil { catchUpDetailID = nil }
        let reader = ReaderWindow(item: item, article: article, screen: screen)
        readerWindow = reader
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated {
                reader.present()
                self?.readerWindow = nil
            }
        }
    }

    func saveQuickAddLink(_ link: QuickAddLink) -> String? {
        if let error = writeLater({ try $0.saveLater(url: link.url, title: link.title, kind: link.laterKind) }) {
            return error
        }
        showGhost("Saved to Later")
        return nil
    }

    func writeLater(_ change: (AppDatabase) throws -> Void) -> String? {
        guard let database else { return "The local store is unavailable." }
        do {
            try change(database)
            scheduleSync()
            return nil
        } catch {
            DiagnosticsRecorder.shared.error("mac.store", "writeLater", error)
            return "Could not update Later: \(error.localizedDescription)"
        }
    }

    #if DEBUG
    static func laterFixture(now: Date, calendar: Calendar) -> SyncResponse {
        if UserDefaults.standard.bool(forKey: "uiLaterOrganization") {
            return SyncResponse(cursor: now.ISO8601Format(), laterItems: LaterOrganizationFixture.items(now: now))
        }
        let url = "https://example.com/blog/a-story"
        var item = LaterItem(id: "test-story", url: url, canonicalUrl: url, title: "A story for Later",
            site: "example.com", kind: .article, estMinutes: 8, savedAt: now, source: .share, updatedAt: now)
        if UserDefaults.standard.bool(forKey: "uiReaderFixture") {
            item.title = "The Night Ferry"
            item.site = "The Sound"
            item.contentVersion = "sample"
        }
        let secondURL = "https://example.com/blog/another-story"
        let second = LaterItem(id: "test-story-two", url: secondURL, canonicalUrl: secondURL, title: "Another story for Later",
            site: "example.com", kind: .article, estMinutes: 5, savedAt: now, source: .share, updatedAt: now)
        let items = [item, second]
        let start = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: now) ?? now
        let block = CatchUpBlock(id: "test-catch-up", startAt: start, endAt: start.addingTimeInterval(30 * 60),
            items: items.map { .init(id: $0.id, title: $0.title, site: $0.site, url: $0.url, estMinutes: $0.estMinutes ?? 0) })
        return SyncResponse(cursor: now.ISO8601Format(), laterItems: items, catchUpBlocks: [block])
    }

    static func cacheReaderFixture(_ database: AppDatabase) throws {
        ReaderBookmark(id: "test-story").reset()
        for key in ["paper", "size", "font", "margins", "spacing"] {
            UserDefaults.standard.removeObject(forKey: "later-reader.\(key)")
        }
        let paragraphs = [
            "At the foot of the hill, where the last streetlight gives out, there is a little wooden shelter with a clock that runs six minutes fast. Everyone on the island knows this. Everyone arrives early anyway.",
            "I came down to the dock one Thursday in October with a notebook and a paper cup of coffee. I wanted to find out who took the last boat across the sound.",
            "For a while it looked as if the answer might be just me. Then a baker rolled up on a bicycle, two empty bread crates strapped to the back. A woman in a green coat came down the steps carrying a violin.",
            "We heard the ferry before we saw it. The low note of the engine came up through the soles of my shoes, and the water under the dock began to tick against the pilings.",
            "“Listen for the change,” the baker said.",
            "There was a small silence. A second later the engine came back an octave higher and the bow slid out of the dark, bright as a kitchen window.",
            "The crossing takes seventeen minutes. In daylight you can spend the whole trip looking back at the island. After dark the glass turns into a mirror and you have to look at your fellow passengers instead.",
            "On the far side of the cabin a boy in a baseball cap was drawing a map. It was a good likeness of the coast, down to the two narrow fingers of land that shelter the marina. But where the town ought to have been he had drawn a very large bird.",
            "His mother leaned over to tell me it was a heron. They had seen it earlier that day standing on the roof of the post office, looking down into the street.",
            "The baker had taken his boots off. He was going over the next morning’s orders in a pocket ledger, adding each column twice, once in pencil and once with a finger.",
            "By the time I thought to open my notebook the woman with the violin was already standing by the door. A line of lamps appeared beyond her shoulder, one at a time, all the way up the hill.",
            "We stepped ashore and scattered. From the top of the ramp I turned to watch the captain walk the length of the empty cabin, switching off the lights.",
        ]
        let blocks = Array(repeating: paragraphs, count: 4).joined().enumerated().map { index, text in
            ["type": index == 4 ? "quote" : "paragraph", "runs": [["text": text]]] as [String: Any]
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "itemId": "test-story", "version": "sample", "title": "The Night Ferry", "author": "Nora Ellis",
            "site": "The Sound", "wordCount": 1560, "blocks": blocks
        ])
        try database.cacheLaterArticle(JSONCoding.decoder.decode(LaterArticle.self, from: data))
    }
    #endif
}
