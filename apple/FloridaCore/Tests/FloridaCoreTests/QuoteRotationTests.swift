import FloridaCore
import Foundation
import Testing

struct QuoteRotationTests {
    @Test func coversEachQuoteInOrderAndKeepsItsPlaceAcrossRefreshes() throws {
        let now = Date(timeIntervalSince1970: 5 * 3600 + 120)
        let steps = QuoteRotation.steps(from: now, quoteCount: 3)
        #expect(steps.prefix(5).map(\.quoteIndex) == [2, 0, 1, 2, 0])
        #expect(steps.prefix(3).map(\.date) == [
            now, Date(timeIntervalSince1970: 6 * 3600), Date(timeIntervalSince1970: 7 * 3600),
        ])

        let last = try #require(steps.last)
        let refreshed = QuoteRotation.steps(from: last.date, quoteCount: 3)
        #expect(refreshed.first == last)
        #expect(refreshed.dropFirst().first?.quoteIndex == (last.quoteIndex + 1) % 3)
    }

    @Test func aSingleQuoteDoesNotScheduleUpdates() {
        let now = Date(timeIntervalSince1970: 120)
        let steps = QuoteRotation.steps(from: now, quoteCount: 1)
        #expect(steps.map(\.date) == [now])
        #expect(steps.map(\.quoteIndex) == [0])
    }
}
