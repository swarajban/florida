import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import GRDB
import Testing
@testable import FloridaKit

struct ReadingProgressTests {
    private let phonePages = ReaderPages(starts: [0, 25, 40, 80], length: 100)
    private let macPages = ReaderPages(starts: [0, 32, 70], length: 96)

    private func article(_ version: String = "v1") throws -> LaterArticle {
        try JSONCoding.decoder.decode(LaterArticle.self, from: Data("""
            {"itemId":"story","version":"\(version)","title":"🫐","author":"Me","site":"Home","wordCount":12,
            "blocks":[{"type":"divider"},{"type":"paragraph","runs":[{"text":"\(String(repeating: "a", count: 74))"}]}]}
            """.utf8))
    }

    @Test func twoStoresResumeAcrossLayoutsAndRestartWithOfflineOutOfOrderTurns() async throws {
        let server = ProgressServer()
        let phone = try Device(server)
        let mac = try Device(server)
        defer { phone.clear(); mac.clear() }
        let story = try article()
        let p = ReaderBookmark(article: story, defaults: phone.defaults, offsets: .phone)
        let m = ReaderBookmark(article: story, defaults: mac.defaults, offsets: .mac)
        try await phone.client.sync()
        try await mac.client.sync()
        p.save(position: 0, pages: phonePages, columns: 1)
        #expect(try await phone.client.sync() == 0)
        p.saveTurn(position: 25, pages: phonePages, columns: 1, now: Fixtures.t0)
        p.saveTurn(position: 40, pages: phonePages, columns: 1, now: Fixtures.t0.addingTimeInterval(1))
        #expect(p.position == 40 && p.percent == 40)
        #expect(await server.puts == 0)
        #expect(try await phone.client.sync() == 1)
        try await mac.client.sync()
        #expect(m.position == 36 && m.percent == 40)
        #expect(macPages.spread(containing: try #require(m.position), columns: 2) == 0..<2)
        let list = ReaderBookmark(id: "story", defaults: mac.defaults)
        let item = try #require(mac.db.laterItems().first)
        #expect(item.readingProgress?.position == 36)
        #expect(item.readingStatus(position: list.position, percent: list.percent, filtered: true) == "Started · 40%")
        m.save(position: 0, pages: macPages, columns: 2)
        #expect(m.position == 36 && m.percent == 40)
        #expect(try await mac.client.sync() == 0)

        m.saveTurn(position: 70, pages: macPages, columns: 2, now: Fixtures.t0.addingTimeInterval(2))
        #expect(m.percent == 100)
        let down = mac.restarted(FakeTransport([.failure(NetworkDown()), .failure(NetworkDown())]))
        await #expect(throws: SyncError.self) { try await down.sync() }
        let reopened = ReaderBookmark(article: story, defaults: try #require(UserDefaults(suiteName: mac.suite)))
        #expect(reopened.percent == 100)
        p.saveTurn(position: 25, pages: phonePages, columns: 1, now: Fixtures.t0.addingTimeInterval(3))
        try await phone.client.sync()
        try await mac.restarted(server).sync()
        #expect(m.position == 21 && m.percent == 25)
        #expect(try await mac.client.sync() == 0)
        #expect(await server.puts == 3)
        m.saveTurn(position: 70, pages: macPages, columns: 2, now: Fixtures.t0.addingTimeInterval(4))
        try await mac.client.sync()
        try await phone.client.sync()
        #expect(p.position == 74 && p.percent == 100)
        #expect(try phone.db.laterItems().first?.status == .queue)
        #expect(try mac.db.laterItems().first?.status == .queue)
    }

    @Test func legacyLayoutDoesNotPublishUntilHooksAndOldServersRetainRetries() async throws {
        let server = ProgressServer()
        let device = try Device(server)
        defer { device.clear() }
        let legacy = ReaderBookmark(id: "story", defaults: device.defaults)
        legacy.save(position: 25, pages: phonePages, columns: 1)
        #expect(try await device.client.sync() == 0)
        legacy.save(position: 40, pages: phonePages, columns: 1)
        #expect(try await device.client.sync() == 0)
        let reader = ReaderBookmark(article: try article(), defaults: device.defaults, offsets: .phone)
        #expect(reader.position == 40 && reader.percent == 40)
        reader.save(position: 40, pages: phonePages, columns: 1)
        let old = FakeTransport([.json(status: 404, body: Data("Not Found".utf8))])
        #expect(try await device.restarted(old).push() == 0)
        #expect(try await device.client.sync() == 1)
        #expect(await server.item.readingProgress?.movedAt == Date(timeIntervalSince1970: 0))
        #expect(try await device.client.sync() == 0)
        await server.replace()
        try await device.client.sync()
        let updated = ReaderBookmark(article: try article("v2"), defaults: device.defaults)
        #expect(updated.position == nil && updated.percent == nil)
        #expect(reader.position == 40)
        reader.saveTurn(position: 80, pages: phonePages, columns: 1)
        #expect(try await device.client.sync() == 0)
        #expect(reader.position == 80 && updated.position == nil)
        updated.saveTurn(position: 25, pages: phonePages, columns: 1)
        legacy.reset()
        #expect(ReaderBookmark.pending(device.defaults).isEmpty)
        #expect(updated.position == nil && reader.position == nil && legacy.percent == nil)
    }

    @Test func cachedLegacyPositionBelongsToTheOldTextEvenWhenTheFirstSyncReplacesIt() async throws {
        let server = ProgressServer()
        let device = try Device(server)
        defer { device.clear() }
        try device.db.apply(SyncResponse(cursor: "before", laterItems: [await server.item]))
        try device.db.cacheLaterArticle(article())
        device.defaults.set(25, forKey: "later-reader.position.story")
        await server.replace()
        try await device.client.sync()
        let cached = ReaderBookmark(article: try article(), defaults: device.defaults)
        let next = ReaderBookmark(article: try article("v2"), defaults: device.defaults)
        #expect(cached.position == 25)
        #expect(next.position == nil)
        #expect(ReaderBookmark.pending(device.defaults).isEmpty)
    }

    @Test func acknowledgementCannotDropANewerTurnOrQueuedLaterEdit() async throws {
        let server = ProgressServer()
        let device = try Device(server)
        defer { device.clear() }
        try await device.client.sync()
        let reader = ReaderBookmark(article: try article(), defaults: device.defaults, offsets: .phone)
        reader.saveTurn(position: 40, pages: phonePages, columns: 1, now: Fixtures.t0)
        let sent = try #require(ReaderBookmark.pending(device.defaults)["story"])
        #expect(try await device.client.push() == 1)
        let accepted = await server.item
        reader.saveTurn(position: 80, pages: phonePages, columns: 1, now: Fixtures.t0.addingTimeInterval(1))
        try device.db.setLaterFavorite(id: "story", isFavorite: true)
        try device.db.setLaterState(id: "story", action: .read)
        try await device.client.pull()
        reader.receive(accepted, sent: sent)
        reader.reject(sent)
        #expect(reader.position == 80 && reader.percent == 100)
        let saved = try #require(device.db.laterItems(status: .read).first)
        #expect(saved.isFavorite)
        #expect(try device.db.pendingWrites().count == 1)
        #expect(ReaderBookmark.pending(device.defaults).count == 1)
    }

    @Test func definitiveRejectionsKeepLocalPositionButDoNotRetryOrBlockOtherDevices() async throws {
        let server = ProgressServer()
        let device = try Device(server)
        defer { device.clear() }
        try await device.client.sync()
        let reader = ReaderBookmark(article: try article(), defaults: device.defaults, offsets: .phone)
        let empty = await server.item
        for response in [ScriptedResponse.error(400, "clock skew"), .error(404, "missing"), try .ok(empty)] {
            reader.saveTurn(position: 40, pages: phonePages, columns: 1, now: .distantFuture)
            let transport = FakeTransport([response])
            let client = device.restarted(transport)
            _ = try await client.push()
            #expect(reader.position == 40)
            #expect(try await client.push() == 0)
            #expect(transport.requests.count == 1)
            #expect(ReaderBookmark.pending(device.defaults).isEmpty)
        }
        var remote = empty
        remote.readingProgress = ReadingProgress(version: "v1", position: 21, percent: 25, movedAt: Fixtures.t0)
        reader.receive(remote)
        #expect(reader.position == 25)
        var deleted = empty
        deleted.deletedAt = Fixtures.t0
        try device.db.apply(SyncResponse(cursor: "deleted", laterItems: [deleted]))
        reader.saveTurn(position: 80, pages: phonePages, columns: 1)
        #expect(try await device.client.push() == 0)
        #expect(ReaderBookmark.pending(device.defaults).isEmpty)
        #expect(await server.puts == 0)
    }

    @Test func migrationBackfillsProgressWithoutDroppingContentOrQueue() throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v18-later-organization")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO syncState (key, value) VALUES ('cursor', 'before-progress');
                INSERT INTO laterItem (id, url, canonicalUrl, title, site, kind, savedAt, source, updatedAt, contentVersion)
                VALUES ('story', '', '', 'Story', '', 'article', ?, 'share', ?, 'v1');
                INSERT INTO laterContent (itemId, version, body) VALUES ('story', 'v1', ?)
                """, arguments: [Fixtures.t0, Fixtures.t0, try JSONCoding.encoder.encode(article())])
            var write = PendingWrite(entity: .laterItem, entityId: "story", op: .patch, body: nil, createdAt: Fixtures.t0)
            try write.insert(db)
        }
        let db = try AppDatabase(writer: queue)
        #expect(try db.cursor() == nil)
        #expect(try db.laterArticle(id: "story")?.version == "v1")
        #expect(try db.pendingWrites().map(\.entityId) == ["story"])
    }
}

private struct Device {
    let db: AppDatabase
    let suite: String
    let defaults: UserDefaults
    let client: SyncClient
    static let config = ServerConfig(baseURL: URL(string: "https://example.com")!, token: "test")

    init(_ server: ProgressServer) throws {
        db = try AppDatabase.inMemory()
        suite = UUID().uuidString
        defaults = try #require(UserDefaults(suiteName: suite))
        client = SyncClient(database: db, config: Self.config, transport: server, bookmarkSuite: suite)
    }

    func restarted(_ transport: any HTTPTransport) -> SyncClient {
        SyncClient(database: db, config: Self.config, transport: transport, bookmarkSuite: suite)
    }

    func clear() { defaults.removePersistentDomain(forName: suite) }
}

private actor ProgressServer: HTTPTransport {
    private(set) var item = LaterItem(id: "story", url: "", canonicalUrl: "", title: "Story", site: "",
        kind: .article, savedAt: Fixtures.t0, source: .share, updatedAt: Fixtures.t0, contentVersion: "v1")
    private(set) var puts = 0

    func replace() {
        item.contentVersion = "v2"
        item.updatedAt.addTimeInterval(1)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        if url.path == "/api/sync" {
            return (try JSONCoding.encoder.encode(SyncResponse(cursor: "cursor", laterItems: [item])), response)
        }
        #expect(url.path == "/api/later/story/progress" && request.httpMethod == "PUT")
        puts += 1
        let progress = try JSONCoding.decoder.decode(ReadingProgress.self, from: #require(request.httpBody))
        if progress.version == item.contentVersion, progress.movedAt > (item.readingProgress?.movedAt ?? .distantPast) {
            item.readingProgress = progress
            item.updatedAt.addTimeInterval(1)
        }
        return (try JSONCoding.encoder.encode(item), response)
    }
}
