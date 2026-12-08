import Foundation
import GRDB

extension AppDatabase {
    public struct SeriesEditMutation: Codable, Equatable, Sendable {
        struct Member: Codable, Equatable, Sendable {
            let before: CalendarEvent
            let after: CalendarEvent
        }

        let fields: [EventEdit.Field]
        let members: [Member]
        var rollbackBaseline: [CalendarEvent]? = nil
        public var eventID: String { members[0].before.id }
    }

    public func editEventSeries(
        _ edit: EventEdit, original: CalendarEvent, calendar: Calendar, now: Date = Date()
    ) throws -> SeriesEditMutation {
        try writer.write { db in
            guard let anchor = try CalendarEvent.fetchOne(db, id: original.id),
                  anchor.recurringEventId == original.recurringEventId, anchor.calendarId == original.calendarId,
                  anchor.deletedAt == nil, anchor.status != "cancelled" else { throw WriteError.eventNoLongerExists }
            guard !edit.fields.isEmpty, edit.seriesRestriction(from: anchor, calendar: calendar) == nil,
                  let members = try Self.seriesEditMembers(anchor, in: db) else { throw WriteError.unsupportedSeriesEdit }
            if edit.fields.contains(.timing), !EventEdit.matches(anchor, original, fields: [.timing]) {
                throw WriteError.unsupportedSeriesEdit
            }
            try Self.requireNoPendingEventWrites(members, in: db)
            let mutation = SeriesEditMutation(fields: edit.fields, members: members.map { member in
                .init(before: member, after: edit.applyingToSeriesMember(member, relativeTo: anchor))
            })
            try Self.queueSeriesEdit(mutation, guests: edit.attendees, in: db, now: now)
            return mutation
        }
    }

    public func undoEventSeriesEdit(_ mutation: SeriesEditMutation, now: Date = Date()) throws -> Bool {
        try writer.write { db in
            guard let anchor = try CalendarEvent.fetchOne(db, id: mutation.eventID),
                  anchor.recurringEventId == mutation.members[0].after.recurringEventId,
                  anchor.calendarId == mutation.members[0].after.calendarId,
                  let members = try Self.seriesEditMembers(anchor, in: db), members.count == mutation.members.count
            else { return false }
            var remaining = Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0) })
            var reversed: [SeriesEditMutation.Member] = []
            for snapshot in mutation.members {
                let renamed = mutation.fields.contains(.timing) && remaining[snapshot.after.id] == nil
                    ? remaining.values.filter { EventEdit.matches($0, snapshot.after, fields: [.timing]) } : []
                let id = renamed.count == 1 ? renamed[0].id : snapshot.after.id
                guard let live = remaining.removeValue(forKey: id),
                      EventEdit.matches(live, snapshot.after, fields: mutation.fields) else { return false }
                reversed.append(.init(before: live, after: EventEdit.copy(fields: mutation.fields, from: snapshot.before, to: live)))
            }
            let pending = try Self.queuedSeriesEdit(db, id: anchor.id)
            try Self.requireNoPendingEventWrites(members.filter { pending == nil || $0.id != anchor.id }, in: db)
            if pending?.fields == mutation.fields, try !Self.seriesEditAttempted(db, id: anchor.id) {
                try PendingWrite.filter(Column("entity") == "event" && Column("entityId") == anchor.id).deleteAll(db)
                try Self.restoreSeriesEdit(db, id: anchor.id)
                return true
            }
            let undo = SeriesEditMutation(fields: mutation.fields, members: reversed, rollbackBaseline: pending?.members.map(\.before))
            let guests = mutation.fields.contains(.attendees)
                ? EventEdit.guestWrites(undo.members[0].after).sorted { $0.email < $1.email } : nil
            try Self.queueSeriesEdit(undo, guests: guests, in: db, now: now)
            return true
        }
    }

    private static func seriesEditMembers(_ anchor: CalendarEvent, in db: Database) throws -> [CalendarEvent]? {
        guard let series = anchor.recurringEventId, anchor.deletedAt == nil, anchor.status != "cancelled" else { return nil }
        let others = try CalendarEvent
            .filter(Column("calendarId") == anchor.calendarId && Column("recurringEventId") == series)
            .filter(Column("id") != anchor.id && Column("deletedAt") == nil && Column("status") != "cancelled")
            .order(Column("id")).fetchAll(db)
        return [anchor] + others
    }

    private static func requireNoPendingEventWrites(_ members: [CalendarEvent], in db: Database) throws {
        let ids = Set(members.map(\.id))
        guard try !PendingWrite.filter(Column("entity") == "event").fetchAll(db).contains(where: { ids.contains($0.entityId) })
        else { throw WriteError.seriesEditPending }
    }

    private static func queueSeriesEdit(
        _ mutation: SeriesEditMutation, guests: [EventAttendeeWrite]?, in db: Database, now: Date
    ) throws {
        guard var write = EventWrite(mutation.members[0].after) else { throw WriteError.eventWithoutTimes(id: mutation.eventID) }
        write.scope = .series
        write.seriesFields = mutation.fields
        write.attendees = mutation.fields.contains(.attendees) ? guests : nil
        for snapshot in mutation.members {
            var updated = snapshot.after
            updated.updatedAt = now
            try updated.update(db)
        }
        try storeSeriesEdit(db, mutation: mutation)
        try Self.enqueue(db, entity: .event, id: mutation.eventID, op: .put, body: try JSONCoding.encoder.encode(write), now: now)
    }

    static func queuedSeriesEdit(_ db: Database, id: String) throws -> SeriesEditMutation? {
        guard let value = try String.fetchOne(db, sql: "SELECT value FROM syncState WHERE key = ?", arguments: ["series-edit:\(id)"])
        else { return nil }
        return try JSONCoding.decoder.decode(SeriesEditMutation.self, from: Data(value.utf8))
    }

    private static func storeSeriesEdit(_ db: Database, mutation: SeriesEditMutation) throws {
        let value = String(decoding: try JSONCoding.encoder.encode(mutation), as: UTF8.self)
        try db.execute(sql: "INSERT OR REPLACE INTO syncState (key, value) VALUES (?, ?)", arguments: ["series-edit:\(mutation.eventID)", value])
    }

    static func requireNoQueuedSeriesEdit(_ db: Database, event: CalendarEvent) throws {
        guard let series = event.recurringEventId else { return }
        let busy = try Bool.fetchOne(db, sql: """
            SELECT EXISTS (
                SELECT 1 FROM pendingWrite p JOIN event e ON e.id = p.entityId
                WHERE p.entity = 'event' AND p.op = 'put' AND e.calendarId = ? AND e.recurringEventId = ?
                  AND json_extract(CAST(p.body AS TEXT), '$.scope') = 'series'
                  AND (e.id != ? OR json_type(CAST(p.body AS TEXT), '$.seriesFields') = 'array')
            )
            """, arguments: [event.calendarId, series, event.id])
        if busy == true { throw WriteError.seriesEditPending }
    }

    static func eventsDeferredBySeriesEdits(_ db: Database, incoming: [CalendarEvent]) throws -> Set<String> {
        guard !incoming.isEmpty else { return [] }
        let snapshots = try String.fetchAll(db, sql: "SELECT value FROM syncState WHERE key GLOB 'series-edit:*'")
        let edits = try snapshots.map { try JSONCoding.decoder.decode(SeriesEditMutation.self, from: Data($0.utf8)) }
        let held = Set(edits.flatMap { $0.members.map { $0.before.id } })
        let anchors = edits.map { $0.members[0].before }
        return Set(incoming.filter { event in
            held.contains(event.id) || anchors.contains {
                $0.calendarId == event.calendarId && $0.recurringEventId == event.recurringEventId
            }
        }.map(\.id))
    }

    static func restoreSeriesEdit(_ db: Database, id: String) throws {
        guard let mutation = try queuedSeriesEdit(db, id: id) else { return }
        let baseline = Dictionary(uniqueKeysWithValues: (mutation.rollbackBaseline ?? []).map { ($0.id, $0) })
        for snapshot in mutation.members {
            guard let live = try CalendarEvent.fetchOne(db, id: snapshot.after.id), live.deletedAt == nil,
                  live.status != "cancelled", EventEdit.matches(live, snapshot.after, fields: mutation.fields),
                  try PendingWrite.filter(Column("entity") == "event" && Column("entityId") == live.id).fetchCount(db) == 0
            else { continue }
            try EventEdit.copy(fields: mutation.fields, from: baseline[live.id] ?? snapshot.before, to: live).update(db)
        }
        try clearSeriesEdit(db, id: id)
    }

    static func clearSeriesEdit(_ db: Database, id: String) throws {
        try db.execute(sql: "DELETE FROM syncState WHERE key IN (?, ?)", arguments: ["series-edit:\(id)", "series-edit-attempted:\(id)"])
    }

    static func rebaseSeriesEdit(_ db: Database, acknowledged: PendingWrite) throws {
        guard let body = acknowledged.body,
              (try? JSONCoding.decoder.decode(EventWrite.self, from: body))?.seriesFields != nil,
              var mutation = try queuedSeriesEdit(db, id: acknowledged.entityId), mutation.rollbackBaseline != nil
        else { return }
        mutation.rollbackBaseline = nil
        try storeSeriesEdit(db, mutation: mutation)
    }

    private static func seriesEditAttempted(_ db: Database, id: String) throws -> Bool {
        try String.fetchOne(db, sql: "SELECT value FROM syncState WHERE key = ?", arguments: ["series-edit-attempted:\(id)"]) != nil
    }

    func nextEventWriteForPush(seq: Int64) throws -> PendingWrite? {
        try writer.write { db in
            guard let write = try PendingWrite.fetchOne(db, key: seq) else { return nil }
            try db.execute(sql: """
                INSERT OR IGNORE INTO syncState (key, value)
                SELECT ?, '1' FROM syncState WHERE key = ?
                """, arguments: ["series-edit-attempted:\(write.entityId)", "series-edit:\(write.entityId)"])
            return write
        }
    }
}
