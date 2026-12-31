import Foundation
import GRDB
import Testing
@testable import FloridaKit

@Suite struct LaterOrganizationTests {
    private let now = Fixtures.t0
    private let config = ServerConfig(baseURL: URL(string: "https://example.com")!, token: "test")
    private let article = Data("""
        {"itemId":"story","version":"v1","title":"Story","site":"Example","wordCount":2,
        "blocks":[{"type":"paragraph","runs":[{"text":"Hello world"}]}]}
        """.utf8)

    private var story: LaterItem {
        LaterItem(id: "story", url: "https://example.com", canonicalUrl: "https://example.com",
                  title: "Story", site: "Example", kind: .article, savedAt: now, source: .share,
                  updatedAt: now, contentVersion: "v1", labels: ["Finance"])
    }

    private func fields(_ write: PendingWrite) throws -> [String: Any] {
        let body = try #require(write.body)
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func legacy(_ item: LaterItem) throws -> Data {
        let data = try JSONCoding.encoder.encode(item)
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields.removeValue(forKey: "labels")
        fields.removeValue(forKey: "isFavorite")
        return try JSONSerialization.data(withJSONObject: fields)
    }

    @Test func upgradePreservesCacheAndCoalescesWithLegacyReadIntent() throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v17-later-content")
        let state = Data(#"{"action":"read","at":"2026-11-08T00:00:00.000Z"}"#.utf8)
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO syncState (key, value) VALUES ('cursor', 'old');
                INSERT INTO laterItem (id, url, canonicalUrl, title, site, kind, savedAt, source, updatedAt, contentVersion)
                VALUES ('story', 'https://example.com', 'https://example.com', 'Story', 'Example', 'article', ?, 'share', ?, 'v1');
                INSERT INTO laterContent (itemId, version, body) VALUES ('story', 'v1', ?);
                """, arguments: [now, now, article])
            var write = PendingWrite(entity: .laterItem, entityId: "story", op: .patch, body: state, createdAt: now)
            try write.insert(db)
        }
        let db = try AppDatabase(writer: queue)
        #expect(try db.cursor() == nil)
        let original = try #require(try db.laterItems().first)
        #expect(original.labels.isEmpty && !original.isFavorite)
        #expect(try db.pendingWrites().first?.body == state)
        try db.setLaterFavorite(id: "story", isFavorite: true)
        let write = try #require(try db.pendingWrites().first)
        let patch = try fields(write)
        #expect(patch["action"] as? String == "read")
        #expect(patch["isFavorite"] as? Bool == true)
        #expect(patch["labels"] == nil)
        #expect(try db.laterArticle(id: "story")?.version == "v1")
    }

    @Test func offlineCaptureKeepsSparseIntentAndExplicitClearsThroughRetry() async throws {
        let db = try AppDatabase.inMemory()
        let item = try db.saveLater(url: story.url, kind: .article, now: now)
        try db.setLaterState(id: item.id, action: .archive, now: now)
        try db.setLaterFavorite(id: item.id, isFavorite: true)
        let first = try #require(try db.pendingWrites().first)
        #expect(try fields(first)["labels"] == nil)
        try db.setLaterLabels(id: item.id, labels: ["Philosophy"])
        try db.setLaterFavorite(id: item.id, isFavorite: false)
        try db.setLaterLabels(id: item.id, labels: [])
        let writes = try db.pendingWrites()
        #expect(writes.count == 1 && writes[0].op == .put)
        let put = try fields(writes[0])
        #expect(put["url"] as? String == item.url)
        #expect(put["labels"] as? [String] == [])
        #expect(put["isFavorite"] as? Bool == false)
        #expect(put["state"] as? [String: String] == ["action": "archive", "at": JSONCoding.formatInstant(now)])
        var accepted = item
        accepted.apply(.archive, at: now)
        let transport = FakeTransport([.failure(NetworkDown()), try .ok(accepted)])
        let client = SyncClient(database: db, config: config, transport: transport)
        await #expect(throws: SyncError.self) { try await client.push() }
        try db.apply(SyncResponse(cursor: "stale", laterItems: [item]))
        #expect(try db.laterItems(status: .archived) == [accepted])
        #expect(try await client.push() == 1)
        #expect(transport.requests.map(\.method) == ["PUT", "PUT"])
        #expect(transport.requests.map(\.body) == [writes[0].body, writes[0].body])
        #expect(try db.pendingWrites().isEmpty)
    }

    @Test func favoritingAcceptsNewAutoLabelsAndProtectsAgainstStalePull() async throws {
        let db = try AppDatabase.inMemory()
        try db.apply(SyncResponse(cursor: "first", laterItems: [story]))
        try db.cacheLaterArticle(JSONCoding.decoder.decode(LaterArticle.self, from: article))
        try db.setLaterFavorite(id: story.id, isFavorite: true)
        let first = try #require(try db.pendingWrites().first)
        #expect(Set(try fields(first).keys) == ["isFavorite"])
        var remote = story
        remote.labels = ["LLM setup optimization"]
        remote.apply(.archive, at: now.addingTimeInterval(60))
        try db.apply(SyncResponse(cursor: "auto", laterItems: [remote]))
        var accepted = remote
        accepted.isFavorite = true
        #expect(try db.laterItems(status: .archived) == [accepted])
        accepted.updatedAt = now.addingTimeInterval(90)
        let transport = FakeTransport([try .ok(accepted)])
        let client = SyncClient(database: db, config: config, transport: transport)
        #expect(try await client.push() == 1)
        #expect(transport.requests.first?.method == "PATCH")
        try db.apply(SyncResponse(cursor: "stale", laterItems: [remote]))
        #expect(try db.laterItems(status: .archived) == [accepted])
        #expect(try db.laterArticle(id: story.id)?.blocks.first?.runs.first?.text == "Hello world")
        try db.setLaterLabels(id: story.id, labels: ["  LLM  Setup ", "llm setup", "Finance"])
        let update = try fields(#require(try db.pendingWrites().first))
        #expect(Set(update.keys) == ["labels"])
        #expect(update["labels"] as? [String] == ["LLM Setup", "Finance"])
        #expect(try db.laterItems(status: .archived).first?.isFavorite == true)
        try db.setLaterState(id: story.id, action: .read, now: now)
        let final = try fields(#require(try db.pendingWrites().first))
        #expect(Set(final.keys) == ["action", "at", "labels"])
        #expect(final["action"] as? String == "read")
        #expect(final["labels"] as? [String] == ["LLM Setup", "Finance"])
    }

    @Test func supersededPutAndPatchOnlySendRemainingEdits() throws {
        let db = try AppDatabase.inMemory()
        var item = try db.saveLater(url: story.url, kind: .video, now: now)
        try db.setLaterFavorite(id: item.id, isFavorite: true)
        let put = try #require(try db.pendingWrites().first)
        try db.setLaterLabels(id: item.id, labels: ["Finance"])
        item.isFavorite = true
        item.title = "Video"
        try db.completeLaterWrite(put, accepted: item)
        let patch = try #require(try db.pendingWrites().first)
        #expect(patch.op == .patch)
        #expect(Set(try fields(patch).keys) == ["labels"])
        try db.setLaterState(id: item.id, action: .read, now: now)
        try db.setLaterLabels(id: item.id, labels: [])
        item.labels = ["Finance"]
        try db.completeLaterWrite(patch, accepted: item)
        let newer = try #require(try db.pendingWrites().first)
        #expect(try fields(newer)["labels"] as? [String] == [])
        #expect(try fields(newer)["action"] as? String == "read")
        let local = try #require(try db.laterItems(status: .read).first)
        #expect(local.isFavorite && local.labels.isEmpty && local.title == "Video")
        try db.deleteLater(id: item.id)
        try db.completeLaterWrite(newer, accepted: item)
        #expect(try db.laterItems(status: nil).isEmpty)
        #expect(try db.pendingWrites().first?.op == .delete)
    }

    @Test func oldServerCannotSilentlyAcknowledgeOrEraseOrganization() async throws {
        let db = try AppDatabase.inMemory()
        var item = try db.saveLater(url: story.url, kind: .article, now: now)
        try db.setLaterLabels(id: item.id, labels: ["Philosophy"])
        try db.setLaterFavorite(id: item.id, isFavorite: true)
        let old = try legacy(item)
        item.isFavorite = true
        item.labels = ["Philosophy"]
        let transport = FakeTransport([.ok(old), .error(400, "validation failed"), .ok(old), try .ok(item)])
        let client = SyncClient(database: db, config: config, transport: transport)
        _ = try await client.push()
        #expect(try db.pendingWrites().first?.op == .patch)
        #expect(try await client.push() == 0)
        #expect(await client.lastRejectedWrites.isEmpty)
        #expect(try db.laterItems() == [item])
        #expect(try await client.push() == 1)
        #expect(transport.requests.map(\.method) == ["PUT", "PATCH", "GET", "PATCH"])
        #expect(try db.pendingWrites().isEmpty)
        try db.apply(SyncResponse(cursor: "legacy", laterItems: [JSONCoding.decoder.decode(LaterItem.self, from: old)]))
        #expect(try db.laterItems() == [item])
    }

    @Test func validationAndDeletionDoNotCreateOrReplaceWrites() throws {
        let db = try AppDatabase.inMemory()
        try db.apply(SyncResponse(cursor: "first", laterItems: [story]))
        #expect(throws: LaterLabels.ValidationError.self) { try db.setLaterLabels(id: story.id, labels: [" "]) }
        #expect(try db.pendingWrites().isEmpty)
        try db.deleteLater(id: story.id)
        #expect(throws: AppDatabase.LaterWriteError.self) { try db.setLaterFavorite(id: story.id, isFavorite: true) }
        #expect(try db.pendingWrites().first?.op == .delete)
    }

    @Test(arguments: [["Philosophy"], [], nil] as [[String]?])
    func retryingAnUnconfirmedSaveRetainsOnlyExplicitIntent(labels: [String]?) async throws {
        let db = try AppDatabase.inMemory()
        let item = try db.saveLater(url: story.url, kind: .article, now: now)
        try db.setLaterState(id: item.id, action: .archive, now: now)
        if let labels { try db.setLaterLabels(id: item.id, labels: labels) }
        let client = SyncClient(database: db, config: config, transport: FakeTransport([.error(404, "Later item not found")]))
        try await client.discard(#require(try db.pendingWrites().first))
        #expect(try db.pendingWrites().isEmpty)
        try db.setLaterFavorite(id: item.id, isFavorite: true)
        let retry = try #require(try db.pendingWrites().first)
        let put = try fields(retry)
        #expect(retry.op == .put)
        #expect(put["labels"] as? [String] == labels)
        #expect(put["isFavorite"] as? Bool == true)
        #expect(put["state"] as? [String: String] == ["action": "archive", "at": JSONCoding.formatInstant(now)])
    }

    @Test func discardingAnUnsupportedPatchRevertsOnlyTheEditedField() async throws {
        let db = try AppDatabase.inMemory()
        try db.apply(SyncResponse(cursor: "first", laterItems: [story]))
        try db.setLaterFavorite(id: story.id, isFavorite: true)
        let transport = FakeTransport([.ok(try legacy(story))])
        let client = SyncClient(database: db, config: config, transport: transport)
        try await client.discard(#require(try db.pendingWrites().first))
        #expect(try db.pendingWrites().isEmpty)
        #expect(try db.laterItems() == [story])
    }

    @Test func legacyUnconfirmedMarkerKeepsReadTimestampWithoutInferringLabels() throws {
        let db = try AppDatabase.inMemory()
        let item = try db.saveLater(url: story.url, kind: .article, now: now)
        try db.setLaterState(id: item.id, action: .read, now: now)
        try db.removePendingWrite(seq: #require(try db.pendingWrites().first?.seq))
        try db.writer.write { db in
            try db.execute(sql: "UPDATE syncState SET value = '1' WHERE key = ?", arguments: ["later-unconfirmed:\(item.id)"])
        }
        try db.setLaterFavorite(id: item.id, isFavorite: true)
        let put = try fields(#require(try db.pendingWrites().first))
        #expect(put["state"] as? [String: String] == ["action": "read", "at": JSONCoding.formatInstant(now)])
        #expect(put["labels"] == nil)
    }
}
