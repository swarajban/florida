import Foundation
import FloridaCore
import Testing

@Suite struct ReaderSpreadTests {
    @Test func fitsSpreadsToTheMeasureAndType() {
        func spread(_ width: CGFloat, size: CGFloat = 20) -> ReaderSpread {
            ReaderSpread(viewport: CGSize(width: width, height: 535.7), typeSize: size, margins: 1)
        }
        #expect(spread(840).columns == 1)
        #expect(spread(840).pageSize == CGSize(width: 640, height: 535))
        #expect(spread(1200).columns == 2)
        #expect(spread(1200, size: 30).columns == 1)
        #expect(spread(2400).pageSize.width == 640)
        #expect(spread(1200).pageSize.width * 2 + spread(1200).gutter <= 1200 - 112)
    }

    @Test func oneTurnPerGestureAlongDominantAxis() {
        var swipe = ReaderSwipe()
        #expect(swipe.consume(dx: -24, dy: 2) == nil)
        #expect(swipe.consume(dx: -31, dy: 1) == 1)
        #expect(swipe.consume(dx: -100, dy: 0) == nil)
        swipe = ReaderSwipe()
        #expect(swipe.consume(dx: -10, dy: 60) == -1)
    }
}
