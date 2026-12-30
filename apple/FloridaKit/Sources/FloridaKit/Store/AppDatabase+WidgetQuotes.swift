import Foundation
import GRDB

extension AppDatabase {
    public func widgetQuotes() throws -> [WidgetQuote]? {
        try writer.read { db in
            guard let json = try String.fetchOne(db, sql: "SELECT value FROM syncState WHERE key = 'widget-quotes'") else {
                return nil
            }
            return try JSONCoding.decoder.decode([WidgetQuote].self, from: Data(json.utf8))
        }
    }

    static func replaceWidgetQuotes(_ quotes: [WidgetQuote], in db: Database) throws {
        let json = try String(decoding: JSONCoding.encoder.encode(quotes), as: UTF8.self)
        try db.execute(sql: """
            INSERT INTO syncState (key, value) VALUES ('widget-quotes', ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value WHERE syncState.value <> excluded.value
            """, arguments: [json])
    }
}
