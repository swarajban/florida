import Foundation
import Testing
@testable import FloridaKit

struct EventSeriesStoreTests {
    @Test func seriesEditQueuesOnceAndUndoRestoresEveryMember() throws {
        let db = try AppDatabase.inMemory()
        let (first, peer) = try seed(db)
        var draft = first
        draft.summary = "New name"
        draft.startAt = first.startAt?.addingTimeInterval(900)
        draft.endAt = first.endAt?.addingTimeInterval(1_800)
        let edit = EventEdit(original: first, draft: draft, attendees: [.init(email: "new@example.com")])
        let mutation = try db.editEventSeries(edit, original: first, calendar: utc)
        let writes = try db.pendingWrites()
        #expect(writes.map(\.entityId) == [first.id])
        let body = try JSONCoding.decoder.decode(EventWrite.self, from: try #require(writes.first?.body))
        #expect(body.scope == .series && body.seriesFields == [.summary, .timing, .attendees])
        let changed = try #require(try db.event(id: peer.id))
        #expect(changed.summary == "New name" && changed.location == peer.location)
        #expect(changed.startAt == peer.startAt?.addingTimeInterval(900))
        #expect(changed.endAt == peer.endAt?.addingTimeInterval(1_800))
        #expect(changed.attendees?.map(\.email) == ["new@example.com"])
        try db.apply(SyncResponse(cursor: "stale", events: [peer]))
        #expect(try db.event(id: peer.id)?.summary == "New name")
        #expect(try db.undoEventSeriesEdit(mutation))
        #expect(try db.event(id: peer.id)?.summary == peer.summary)
        #expect(try db.event(id: peer.id)?.startAt == peer.startAt)
        #expect(try db.event(id: peer.id)?.attendees == peer.attendees)
        #expect(try db.pendingWrites().isEmpty)
    }

    @Test func rejectedSeriesEditRestoresPeersWithoutRollingBackUnrelatedFields() throws {
        let db = try AppDatabase.inMemory()
        let (first, peer) = try seed(db)
        var draft = first
        draft.summary = "New name"
        let mutation = try db.editEventSeries(EventEdit(original: first, draft: draft), original: first, calendar: utc)
        let pending = try #require(try db.pendingWrites().first)
        try db.resolveDroppedWrite(pending, serverCopy: .live(first))
        #expect(try db.event(id: peer.id)?.summary == peer.summary)
        #expect(try db.event(id: peer.id)?.location == peer.location)
        #expect(try db.pendingWrites().isEmpty)
        #expect(try !db.undoEventSeriesEdit(mutation))
    }

    @Test(arguments: [false, true])
    func undoWhilePushIsInFlightQueuesInverseAndUsesAcknowledgedRollback(_ accepted: Bool) throws {
        let db = try AppDatabase.inMemory()
        let (first, peer) = try seed(db)
        var draft = first
        draft.summary = "New name"
        let mutation = try db.editEventSeries(EventEdit(original: first, draft: draft), original: first, calendar: utc)
        let sending = try #require(try db.pendingWrites().first?.seq)
        let sent = try #require(try db.nextEventWriteForPush(seq: sending))
        #expect(try db.undoEventSeriesEdit(mutation))
        #expect(try db.event(id: peer.id)?.summary == peer.summary)
        let pending = try #require(try db.pendingWrites().first)
        let write = try JSONCoding.decoder.decode(EventWrite.self, from: try #require(pending.body))
        #expect(write.summary == first.summary && write.scope == .series && write.seriesFields == [.summary])
        #expect(pending.seq != sending)
        if accepted {
            try db.completePendingWrite(sent, record: draft)
        } else {
            try db.resolveDroppedWrite(sent, serverCopy: .live(first))
        }
        try db.resolveDroppedWrite(pending, serverCopy: .live(accepted ? draft : first))
        #expect(try db.event(id: peer.id)?.summary == (accepted ? draft.summary : peer.summary))
    }

    @Test func undoStillWorksWhenGoogleRenamesMovedPeers() throws {
        let db = try AppDatabase.inMemory()
        let (first, peer) = try seed(db)
        var draft = first
        draft.startAt = first.startAt?.addingTimeInterval(900)
        draft.endAt = first.endAt?.addingTimeInterval(900)
        let mutation = try db.editEventSeries(EventEdit(original: first, draft: draft), original: first, calendar: utc)
        let pending = try #require(try db.pendingWrites().first)
        var renamedPeer = try #require(try db.event(id: peer.id))
        renamedPeer.id = "renamed-peer"
        renamedPeer.googleId = "renamed-peer"
        var deadPeer = peer
        deadPeer.deletedAt = Date()
        try db.apply(SyncResponse(cursor: "renamed", events: [deadPeer, renamedPeer]))
        #expect(try db.cursor() == "seed")
        #expect(try db.event(id: renamedPeer.id) == nil)
        try db.completePendingWrite(pending, record: draft)
        try db.apply(SyncResponse(cursor: "renamed", events: [deadPeer, renamedPeer]))
        #expect(try db.cursor() == "renamed")
        #expect(try db.event(id: peer.id) == nil)
        #expect(try db.undoEventSeriesEdit(mutation))
        #expect(try db.event(id: renamedPeer.id)?.startAt == peer.startAt)
    }

    @Test func legacySeriesMoveCannotLeakOptimisticTimesIntoAPeerWrite() throws {
        let db = try AppDatabase.inMemory()
        let (first, peer) = try seed(db)
        let start = try #require(first.startAt).addingTimeInterval(900)
        let end = try #require(first.endAt).addingTimeInterval(900)
        try db.moveEventSeries(instanceId: first.id, start: start, end: end)
        let live = try #require(try db.event(id: peer.id))
        var draft = live
        draft.summary = "Occurrence only"
        #expect(throws: AppDatabase.WriteError.seriesEditPending) {
            try db.saveEvent(draft, original: live)
        }
        #expect(try db.pendingWrites().map(\.entityId) == [first.id])
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func seed(_ db: AppDatabase) throws -> (CalendarEvent, CalendarEvent) {
        var first = Fixtures.event(id: "first", start: "2026-11-18T10:00:00Z", end: "2026-11-18T11:00:00Z", responseStatus: nil)
        first.recurringEventId = "series"
        first.attendees = [.init(email: "guest@example.com", responseStatus: "tentative")]
        var peer = first
        peer.id = "peer"
        peer.googleId = "peer"
        peer.startAt = first.startAt?.addingTimeInterval(7 * 86_400)
        peer.endAt = first.endAt?.addingTimeInterval(7 * 86_400)
        peer.location = "Other room"
        try db.apply(SyncResponse(cursor: "seed", events: [first, peer]))
        return (first, peer)
    }
}
