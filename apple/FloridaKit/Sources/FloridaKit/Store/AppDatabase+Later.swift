import Foundation
import GRDB

extension AppDatabase {
    public enum LaterWriteError: Error, Sendable {
        case invalidLink, itemNoLongerExists
    }

    public func laterItems(status: LaterItem.Status? = .queue) throws -> [LaterItem] {
        try writer.read { db in
            let live = Self.liveLaterItems
            let request = switch status {
            case .queue: live.filter(Column("archivedAt") == nil && Column("readAt") == nil)
            case .read: live.filter(Column("archivedAt") == nil && Column("readAt") != nil)
            case .archived: live.filter(Column("archivedAt") != nil)
            case nil: live
            }
            return try request.fetchAll(db)
        }
    }

    public func observeLaterItems() -> AsyncValueObservation<[LaterItem]> {
        observe { db in try Self.liveLaterItems.fetchAll(db) }
    }

    private static var liveLaterItems: QueryInterfaceRequest<LaterItem> {
        LaterItem.filter(Column("deletedAt") == nil).order(Column("savedAt"), Column("id"))
    }

    @discardableResult
    public func saveLater(
        url: String, title: String? = nil, kind: LaterItem.Kind, source: LaterItem.Source = .manual,
        captureID: UUID = UUID(), now: Date = Date()
    ) throws -> LaterItem {
        let id = captureID.uuidString.lowercased()
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = title.map(TitleText.trimmingWhitespace)
        guard let parsed = LaterItem.webURL(url),
              var canonical = URLComponents(url: parsed, resolvingAgainstBaseURL: false),
              let host = canonical.host?.lowercased(), (title?.utf16.count ?? 0) <= 200
        else { throw LaterWriteError.invalidLink }
        canonical.host = host
        canonical.fragment = nil
        return try writer.write { [canonicalUrl = canonical.string ?? url] db in
            if let item = try LaterItem.fetchOne(db, id: id) {
                guard item.deletedAt == nil, item.url == url else { throw LaterWriteError.itemNoLongerExists }
                return item
            }
            let item = LaterItem(id: id, url: url, canonicalUrl: canonicalUrl,
                title: title.flatMap { $0.isEmpty ? nil : $0 } ?? host, site: host,
                kind: kind, savedAt: now, source: source, updatedAt: now)
            try item.insert(db)
            try Self.enqueueLaterCapture(db, item: item, edits: LaterEdits(), now: now)
            return item
        }
    }

    public func setLaterState(id: String, action: LaterItem.Action, now: Date = Date()) throws {
        try editLater(id: id, edits: LaterEdits(action: action, at: now), now: now)
    }

    public func setLaterLabels(id: String, labels: [String], now: Date = Date()) throws {
        try editLater(id: id, edits: LaterEdits(labels: LaterLabels.normalized(labels)), now: now)
    }

    public func setLaterFavorite(id: String, isFavorite: Bool, now: Date = Date()) throws {
        try editLater(id: id, edits: LaterEdits(isFavorite: isFavorite), now: now)
    }

    private func editLater(id: String, edits: LaterEdits, now: Date) throws {
        try writer.write { db in
            guard var item = try LaterItem.fetchOne(db, id: id), item.deletedAt == nil
            else { throw LaterWriteError.itemNoLongerExists }
            let unconfirmed = try Self.unconfirmedLaterEdits(db, id: id)
            var combined = try Self.pendingLaterWrite(db, id: id)?.laterEdits() ?? unconfirmed ?? LaterEdits()
            combined.merge(edits)
            combined.apply(to: &item)
            try item.update(db)
            if unconfirmed != nil {
                try Self.enqueueLaterCapture(db, item: item, edits: combined, now: now)
            } else {
                try Self.enqueue(db, entity: .laterItem, id: id, op: .patch, body: JSONCoding.encoder.encode(combined), now: now)
            }
        }
    }

    private static func pendingLaterWrite(_ db: Database, id: String) throws -> PendingWrite? {
        try PendingWrite.filter(Column("entity") == "laterItem" && Column("entityId") == id).fetchOne(db)
    }

    static func laterCreationUnconfirmed(_ db: Database, id: String) throws -> Bool {
        try unconfirmedLaterEdits(db, id: id) != nil
    }

    private static func unconfirmedLaterEdits(_ db: Database, id: String) throws -> LaterEdits? {
        guard let value = try String.fetchOne(db, sql: "SELECT value FROM syncState WHERE key = ?",
                                              arguments: ["later-unconfirmed:\(id)"]) else { return nil }
        if value == "1" {
            let item = try LaterItem.fetchOne(db, id: id)
            if let at = item?.archivedAt { return LaterEdits(action: .archive, at: at) }
            if let at = item?.readAt { return LaterEdits(action: .read, at: at) }
            return LaterEdits()
        }
        return try JSONCoding.decoder.decode(LaterEdits.self, from: Data(value.utf8))
    }

    static func clearLaterCreation(_ db: Database, id: String) throws {
        try db.execute(sql: "DELETE FROM syncState WHERE key = ?", arguments: ["later-unconfirmed:\(id)"])
    }

    public func deleteLater(id: String, now: Date = Date()) throws {
        try writer.write { db in
            guard var item = try LaterItem.fetchOne(db, id: id), item.deletedAt == nil else { return }
            item.deletedAt = now
            item.updatedAt = now
            try item.update(db)
            try Self.enqueue(db, entity: .laterItem, id: id, op: .delete, body: nil, now: now)
        }
    }

    static func applyLaterItem(_ db: Database, item: LaterItem, pending: Bool) throws {
        let write = pending ? try pendingLaterWrite(db, id: item.id) : nil
        guard write == nil || (write?.op == .patch && item.deletedAt == nil) else { return }
        let local = try LaterItem.fetchOne(db, id: item.id)
        if let local, local.updatedAt > item.updatedAt, try !laterCreationUnconfirmed(db, id: item.id) { return }
        try clearLaterCreation(db, id: item.id)
        if item.deletedAt != nil {
            try LaterItem.deleteOne(db, id: item.id)
        } else {
            try saveLaterCopy(db, item: item, local: local, edits: write?.laterEdits())
        }
    }

    static func saveLaterCopy(_ db: Database, item: LaterItem, local: LaterItem?, edits: LaterEdits? = nil) throws {
        var copy = item
        if !item.includesLabels { copy.labels = local?.labels ?? [] }
        if !item.includesFavorite { copy.isFavorite = local?.isFavorite ?? false }
        edits?.apply(to: &copy)
        try copy.save(db)
    }

    func completeLaterWrite(_ write: PendingWrite, accepted: LaterItem) throws {
        try writer.write { db in
            let id = write.entityId
            try Self.clearLaterCreation(db, id: id)
            guard var latest = try Self.pendingLaterWrite(db, id: id), latest.op != .delete else { return }
            let sent = try write.laterEdits()
            var remaining = try latest.laterEdits()
            if sent.action == remaining.action && sent.at == remaining.at {
                remaining.action = nil
                remaining.at = nil
            }
            if accepted.includesLabels && sent.labels == remaining.labels { remaining.labels = nil }
            if accepted.includesFavorite && sent.isFavorite == remaining.isFavorite { remaining.isFavorite = nil }
            if remaining == LaterEdits() {
                try latest.delete(db)
            } else {
                latest.op = .patch
                latest.body = try JSONCoding.encoder.encode(remaining)
                try latest.update(db)
            }
            let local = try LaterItem.fetchOne(db, id: id)
            try Self.saveLaterCopy(db, item: accepted, local: local, edits: remaining)
        }
    }

    private struct LaterCapture: Encodable {
        let url: String
        let title: String
        let kind: LaterItem.Kind
        let source: LaterItem.Source
        let savedAt: Date
        let state: LaterEdits?
        let labels: [String]?
        let isFavorite: Bool?
    }

    private static func enqueueLaterCapture(_ db: Database, item: LaterItem, edits: LaterEdits, now: Date) throws {
        let intent = String(decoding: try JSONCoding.encoder.encode(edits), as: UTF8.self)
        try db.execute(sql: "INSERT OR REPLACE INTO syncState (key, value) VALUES (?, ?)",
                       arguments: ["later-unconfirmed:\(item.id)", intent])
        let state = edits.action.map { LaterEdits(action: $0, at: edits.at) }
        let capture = LaterCapture(url: item.url, title: item.title, kind: item.kind,
            source: item.source, savedAt: item.savedAt, state: state, labels: edits.labels, isFavorite: edits.isFavorite)
        try enqueue(db, entity: .laterItem, id: item.id, op: .put, body: JSONCoding.encoder.encode(capture), now: now)
    }
}

struct LaterEdits: Codable, Equatable {
    var action: LaterItem.Action?
    var at: Date?
    var labels: [String]?
    var isFavorite: Bool?

    mutating func merge(_ newer: Self) {
        if let action = newer.action {
            self.action = action
            at = newer.at
        }
        if let labels = newer.labels { self.labels = labels }
        if let isFavorite = newer.isFavorite { self.isFavorite = isFavorite }
    }

    func apply(to item: inout LaterItem) {
        if let action, let at {
            let serverVersion = item.updatedAt
            item.apply(action, at: at)
            item.updatedAt = serverVersion
        }
        if let labels { item.labels = labels }
        if let isFavorite { item.isFavorite = isFavorite }
    }
}

extension PendingWrite {
    func laterEdits() throws -> LaterEdits {
        struct Capture: Decodable { let state: LaterEdits? }
        guard let body else { return LaterEdits() }
        var edits = try JSONCoding.decoder.decode(LaterEdits.self, from: body)
        if op == .put, let state = try JSONCoding.decoder.decode(Capture.self, from: body).state {
            edits.merge(state)
        }
        return edits
    }
}
