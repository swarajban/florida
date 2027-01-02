import Foundation
import GRDB

extension AppDatabase {
    func cachedLaterVersions() throws -> [(id: String, version: String)] {
        try writer.read { db in
            try Row.fetchAll(db, sql: "SELECT itemId, version FROM laterContent").map { ($0["itemId"], $0["version"]) }
        }
    }

    func bookmarkItems(ids: [String]) throws -> [LaterItem] {
        guard !ids.isEmpty else { return [] }
        return try writer.read { db in try LaterItem.filter(ids: ids).fetchAll(db) }
    }

    public func laterArticle(id: String) throws -> LaterArticle? {
        let data = try writer.read { db in
            try Data.fetchOne(db, sql: "SELECT body FROM laterContent WHERE itemId = ?", arguments: [id])
        }
        return try data.map { try JSONCoding.decoder.decode(LaterArticle.self, from: $0) }
    }

    func laterContentNeedingDownload() throws -> [(id: String, version: String)] {
        try writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT i.id, i.contentVersion FROM laterItem i LEFT JOIN laterContent c ON c.itemId = i.id
                WHERE i.deletedAt IS NULL AND i.contentVersion IS NOT NULL AND i.contentVersion IS NOT c.version
                ORDER BY (i.readAt IS NULL AND i.archivedAt IS NULL) DESC, i.savedAt DESC
                """).map { (id: $0["id"], version: $0["contentVersion"]) }
        }
    }

    public func cacheLaterArticle(_ article: LaterArticle) throws {
        guard article.isReadable else { return }
        let data = try JSONCoding.encoder.encode(article)
        try writer.write { db in
            try db.execute(sql: """
                INSERT INTO laterContent (itemId, version, body)
                SELECT id, contentVersion, ? FROM laterItem WHERE id = ? AND contentVersion = ? AND deletedAt IS NULL
                ON CONFLICT (itemId) DO UPDATE SET version = excluded.version, body = excluded.body
                """, arguments: [data, article.itemId, article.version])
        }
    }
}
