import FloridaKit
import Observation
import SwiftUI

@Observable @MainActor
final class BlockDrag {
    let block: DayGridLayout.Block
    private let homeRect: CGRect
    private let anchor: GridBlockDrag
    private let geometry: DayGridGeometry
    private let days: [Date]
    private let visibleDays: Range<Int>
    private(set) var translation: CGSize = .zero
    private(set) var start: Date
    private(set) var end: Date
    private(set) var timeText: String
    @ObservationIgnored private var slot: GridBlockDrag.Slot

    init(block: DayGridLayout.Block, grab: CGPoint, geometry: DayGridGeometry, days: [Date], visibleDays: Range<Int>) {
        self.block = block
        self.geometry = geometry
        self.days = days
        self.visibleDays = visibleDays
        homeRect = geometry.placement(for: block).rect
        let home = GridBlockDrag.Slot(dayIndex: block.dayIndex, startMinute: block.startMinute)
        slot = home
        anchor = GridBlockDrag(home: home, grab: grab, spanMinutes: block.spanMinutes)
        start = block.start
        end = block.end
        timeText = block.timeText
    }

    var hasMoved: Bool { start != block.start }

    var previewRect: CGRect {
        homeRect.offsetBy(dx: translation.width, dy: translation.height)
    }

    func move(to finger: CGPoint, calendar: Calendar) {
        translation = CGSize(
            width: visibleDays.count > 1 ? finger.x - anchor.grab.x : 0,
            height: finger.y - anchor.grab.y)
        let next = anchor.target(
            at: finger, grid: geometry.grid, gutterWidth: Double(geometry.gutterWidth),
            columnWidth: Double(geometry.columnWidth), visibleDays: visibleDays)
        guard next != slot, days.indices.contains(next.dayIndex) else { return }
        slot = next
        if next == anchor.home {
            start = block.start
            end = block.end
            timeText = block.timeText
        } else {
            let dates = next.dates(onDay: days[next.dayIndex], duration: block.end.timeIntervalSince(block.start),
                                   calendar: calendar)
            start = dates.start
            end = dates.end
            timeText = Formatting.timeRange(start, end)
        }
    }
}

struct LiftedGridBlock: View {
    let drag: BlockDrag
    let geometry: DayGridGeometry

    var body: some View {
        let rect = drag.previewRect
        DayGridBlockView(
            block: drag.block, timeText: drag.timeText, showsTime: rect.height >= geometry.timeTextHeight,
            isPast: false, isLifted: true)
            .frame(width: rect.width, height: rect.height)
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
