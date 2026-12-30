import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import GRDB
import Testing
@testable import FloridaKit

struct LaterContentTests {
    @Test func upgradeKeepsSavedItemsAndQueueAndBackfillsVersion() throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v16-catch-up")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO syncState (key, value) VALUES ('cursor', 'before-reader');
                INSERT INTO laterItem (id, url, canonicalUrl, title, site, kind, savedAt, source, updatedAt)
                VALUES ('story', 'https://example.com', 'https://example.com', 'Story', 'Example', 'article', ?, 'share', ?);
                """, arguments: [Fixtures.t0, Fixtures.t0])
            var write = PendingWrite(entity: .laterItem, entityId: "story", op: .patch, body: nil, createdAt: Fixtures.t0)
            try write.insert(db)
        }
        let db = try AppDatabase(writer: queue)
        #expect(try db.cursor() == nil)
        #expect(try db.laterItems().map(\.id) == ["story"])
        #expect(try db.pendingWrites().map(\.entityId) == ["story"])
        #expect(try db.laterContentNeedingDownload().isEmpty)
    }

    @Test func onlyDownloadsNewVersionsAndKeepsLastTextWhenFetchFails() async throws {
        let db = try AppDatabase.inMemory()
        let url = try #require(URL(string: "https://example.com"))
        let transport = FakeTransport([.error(404, "Not found"), .ok(response("one")), .ok(response("one")), .ok(response("two"))])
        let client = SyncClient(database: db, config: ServerConfig(baseURL: url, token: "test"), transport: transport)
        var item = LaterItem(id: "story", url: url.absoluteString, canonicalUrl: url.absoluteString, title: "Story",
                             site: "Example", kind: .article, savedAt: Fixtures.t0, source: .share, updatedAt: Fixtures.t0)
        try db.apply(SyncResponse(cursor: "old", laterItems: [item]))
        await client.prefetchLaterContent().value
        #expect(transport.requests.isEmpty)
        item.contentVersion = "one"
        try db.apply(SyncResponse(cursor: "new", laterItems: [item]))
        await client.prefetchLaterContent().value
        #expect(try db.laterArticle(id: item.id) == nil)
        await client.prefetchLaterContent().value
        await client.prefetchLaterContent().value
        #expect(transport.requests.map(\.path) == ["/api/later/story/content", "/api/later/story/content"])
        #expect(transport.requests.last?.headers["Authorization"] == "Bearer test")
        item.contentVersion = "two"
        try db.apply(SyncResponse(cursor: "updated", laterItems: [item]))
        await client.prefetchLaterContent().value
        #expect(try db.laterArticle(id: item.id)?.version == "one")
        await client.prefetchLaterContent().value
        #expect(try db.laterArticle(id: item.id)?.version == "two")
        #expect(try db.pendingWrites().isEmpty)
        item.deletedAt = Fixtures.t0
        try db.apply(SyncResponse(cursor: "deleted", laterItems: [item]))
        #expect(try db.laterArticle(id: item.id) == nil)
    }

    @Test func overlappingPrefetchesDownloadTheNewVersionWithoutWaitingForAnotherSync() async throws {
        let db = try AppDatabase.inMemory()
        let url = try #require(URL(string: "https://example.com"))
        let transport = LaterContentGate(secondResponse: response("two"))
        let client = SyncClient(database: db, config: ServerConfig(baseURL: url, token: "test"), transport: transport)
        var item = LaterItem(id: "story", url: url.absoluteString, canonicalUrl: url.absoluteString, title: "Story",
                             site: "Example", kind: .article, savedAt: Fixtures.t0, source: .share, updatedAt: Fixtures.t0,
                             contentVersion: "one")
        try db.apply(SyncResponse(cursor: "one", laterItems: [item]))
        let first = await client.prefetchLaterContent()
        await transport.waitForFirstRequest()
        item.contentVersion = "two"
        try db.apply(SyncResponse(cursor: "two", laterItems: [item]))
        let second = await client.prefetchLaterContent()
        await transport.releaseFirstRequest()
        await first.value
        await second.value
        #expect(await transport.count == 2)
        #expect(try db.laterArticle(id: item.id)?.version == "two")
    }

    private func response(_ version: String) -> Data {
        Data("""
            {"status":"ready","itemId":"story","version":"\(version)","title":"Story","site":"Example","wordCount":2,
            "blocks":[{"type":"paragraph","runs":[{"text":"Hello world"}]}]}
            """.utf8)
    }
}

private actor LaterContentGate: HTTPTransport {
    let secondResponse: Data
    private(set) var count = 0
    var started: CheckedContinuation<Void, Never>?
    var release: CheckedContinuation<Void, Never>?

    init(secondResponse: Data) { self.secondResponse = secondResponse }

    func waitForFirstRequest() async {
        if release != nil { return }
        await withCheckedContinuation { started = $0 }
    }

    func releaseFirstRequest() {
        release?.resume()
        release = nil
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        count += 1
        let first = count == 1
        if first {
            await withCheckedContinuation { continuation in
                release = continuation
                started?.resume()
                started = nil
            }
        }
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        return (first ? Data(#"{"status":"pending","itemId":"story"}"#.utf8) : secondResponse, response)
    }
}
