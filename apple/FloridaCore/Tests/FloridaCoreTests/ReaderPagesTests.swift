import Foundation
import Testing
import FloridaCore

@Suite struct ReaderPagesTests {
    @Test func keepsTextPositionWhenRepaginatingAndMovesBySpread() {
        let portrait = ReaderPages(starts: [0, 92, 188, 283, 366], length: 400)
        let landscape = ReaderPages(starts: [0, 63, 128, 195, 253, 325, 390], length: 400)
        let saved = 188
        #expect(portrait.spread(containing: saved, columns: 1) == 2..<3)
        #expect(landscape.spread(containing: saved, columns: 2) == 2..<4)
        #expect(landscape.turn(from: saved, by: 1, columns: 2) == 253)
        #expect(landscape.turn(from: saved, by: -1, columns: 2) == 0)
        #expect(landscape.turn(from: 0, by: -1, columns: 2) == nil)
        #expect(landscape.turn(from: 395, by: 1, columns: 2) == nil)
        #expect(landscape.percent(at: saved, columns: 2) == portrait.percent(at: saved, columns: 1))
        #expect(landscape.percent(at: 395, columns: 2) == 100)
    }

    @Test func readsKnownBlocksWithoutDependingOnFutureBlockPayloads() throws {
        let data = Data("""
            {"status":"ready","itemId":"one","version":"v1","title":"Story","site":"Example","wordCount":2,
            "blocks":[{"type":"gallery","runs":{"new":"shape"}},
                      {"type":"paragraph","runs":[{"text":"Hello world","bold":true}]}]}
            """.utf8)
        guard case .ready(let article) = try JSONDecoder().decode(LaterContentResponse.self, from: data) else {
            Issue.record("Expected a ready article")
            return
        }
        #expect(article.isReadable)
        #expect(article.blocks.compactMap(\.kind) == [.paragraph])
        #expect(article.blocks.last?.runs.first?.bold == true)
    }
}
