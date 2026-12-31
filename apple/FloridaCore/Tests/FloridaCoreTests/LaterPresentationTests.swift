import Foundation
import Testing
@testable import FloridaCore

@Suite struct LaterPresentationTests {
    private let now = Date(timeIntervalSince1970: 1_762_344_000)

    private func item(_ id: String, action: LaterItem.Action = .later, at date: Date? = nil) -> LaterItem {
        var item = LaterItem(id: id, url: "https://example.com", canonicalUrl: "https://example.com",
            title: id, site: "example.com", kind: .article, savedAt: now, source: .share, updatedAt: now)
        item.apply(action, at: date ?? now)
        return item
    }

    @Test func groupsLiveItemsAndCountsThisMonthsArchives() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var deleted = item("deleted", action: .archive)
        deleted.deletedAt = now
        let older = item("older", action: .archive, at: calendar.date(byAdding: .month, value: -1, to: now))
        let later = LaterPresentation(items: [item("queued"), item("done", action: .read),
            item("archived", action: .archive), older, deleted])
        #expect(later.items(in: .queue).map(\.id) == ["queued"])
        #expect(later.items(in: .read).map(\.id) == ["done"])
        #expect(later.items(in: .archived).map(\.id) == ["archived", "older"])
        #expect(later.archivedThisMonth(at: now, calendar: calendar) == "1 archived this month")
        #expect(LaterItem.Status.allCases.map(\.laterDisplayTitle) == ["Queue", "Read", "Archived"])
    }

    @Test func organizationSearchesAllLiveStatusesAndClearsBackToTheQueue() {
        var queued = item("new")
        queued.labels = ["Philosophy", "LLM setup optimization"]
        var read = item("past", action: .read)
        read.labels = ["Finance"]
        read.isFavorite = true
        var archived = item("old", action: .archive)
        archived.labels = ["philosophy"]
        archived.isFavorite = true
        var deleted = item("deleted")
        deleted.deletedAt = now
        deleted.labels = ["Unused"]
        deleted.isFavorite = true
        let later = LaterPresentation(items: [queued, archived, read, deleted])
        #expect(later.labels == ["Finance", "LLM setup optimization", "Philosophy"])
        #expect(later.items(in: .queue, label: "PHILOSOPHY", favoritesOnly: false) == [queued, archived])
        #expect(later.items(in: .read, label: nil, favoritesOnly: true) == [archived, read])
        #expect(later.items(in: .queue, label: "Philosophy", favoritesOnly: true) == [archived])
        #expect(later.items(in: .queue, label: nil, favoritesOnly: false) == [queued])
        #expect(later.items(in: .queue, label: nil, favoritesOnly: false, query: " \n ") == [queued])
        #expect(later.items(in: .queue, label: nil, favoritesOnly: false, query: "  AST ") == [read])
        #expect(later.items(in: .queue, label: nil, favoritesOnly: false, query: "Osop") == [queued, archived])
        #expect(later.items(in: .queue, label: "Philosophy", favoritesOnly: true, query: "OL") == [archived])
        #expect(later.items(in: .queue, label: "Philosophy", favoritesOnly: true, query: "LLM").isEmpty)
        #expect(later.items(in: .queue, label: "Finance", favoritesOnly: true, query: "old").isEmpty)
        #expect(later.items(in: .queue, label: nil, favoritesOnly: false, query: "example.com").isEmpty)
    }

    @Test func normalizesLabelsWithoutLosingOrderOrSpelling() throws {
        let input = [" LLM   setup\toptimization ", "Finance", "finance", "Philosophy\n", "LLM SETUP optimization"]
        #expect(try LaterLabels.normalized(input) == ["LLM setup optimization", "Finance", "Philosophy"])
        #expect(try LaterLabels.normalized([]).isEmpty)
        let twenty = (1...20).map(String.init)
        #expect(try LaterLabels.normalized(twenty + ["  1"]) == twenty)
        let limit = String(repeating: "a", count: 64)
        #expect(try LaterLabels.normalized([limit]) == [limit])
        for invalid in [twenty + ["21"], [limit + "a"], ["\t "], ["bad\0name"]] {
            #expect(throws: LaterLabels.ValidationError.self) { try LaterLabels.normalized(invalid) }
        }
    }

    @Test func decodesOrganizationOnNewAndLegacyLaterRows() throws {
        let payload = Data("""
            {"id":"old","url":"https://example.com","canonicalUrl":"https://example.com","site":"example.com",
            "title":"old","kind":"article","source":"share","savedAt":"2026-11-01T00:00:00Z","updatedAt":"2026-11-01T00:00:00Z"}
            """.utf8)
        var legacy = try JSONCoding.decoder.decode(LaterItem.self, from: payload)
        #expect(legacy.labels.isEmpty && !legacy.isFavorite)
        #expect(!legacy.includesLabels && !legacy.includesFavorite)
        legacy.labels = ["Finance"]
        legacy.isFavorite = true
        let data = try JSONCoding.encoder.encode(legacy)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["labels"] as? [String] == ["Finance"])
        #expect(fields["isFavorite"] as? Bool == true)
        #expect(try JSONCoding.decoder.decode(LaterItem.self, from: data) == legacy)
    }

    @Test func catchUpUsesPlanOrderButDoesNotOfferItemsAlreadyRead() {
        let later = LaterPresentation(items: [item("first"), item("second"), item("done", action: .read)])
        let block = CatchUpBlock(id: "block", startAt: now, endAt: now.addingTimeInterval(600),
            items: ["second", "done", "first"].map {
                CatchUpBlock.Item(id: $0, title: $0, site: "example.com", url: "https://example.com", estMinutes: 5)
            })
        #expect(block.laterDisplayTitle == "Catch up · 3")
        #expect(later.items(in: block).map(\.id) == ["second", "first"])
        #expect(later.items(in: block).map(\.laterEstimateLabel) == ["5 min", "5 min"])
    }

    @Test func onlyPromptsOncePerVisitAndOnlyIfStillQueued() {
        let queued = item("queued")
        let later = LaterPresentation(items: [queued])
        var visit = LaterVisit()
        visit.open(queued)
        #expect(visit.finish(in: later) == queued)
        #expect(visit.finish(in: later) == nil)
        visit.open(queued)
        #expect(visit.finish(in: LaterPresentation(items: [item("queued", action: .read)])) == nil)
        visit.open(item("queued", action: .archive))
        #expect(visit.finish(in: later) == nil)
    }
}
