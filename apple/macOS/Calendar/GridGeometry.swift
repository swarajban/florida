import FloridaKit
import SwiftUI

/// Points for the time grid: a label gutter on the left, then equal day columns. Shared by the
/// drawing code and the hit test so a click lands on what was drawn.
struct GridGeometry {
    let size: CGSize
    let gutterWidth: CGFloat
    let dayCount: Int
    let grid: TimeGrid

    var columnWidth: CGFloat {
        dayCount > 0 ? max(0, size.width - gutterWidth) / CGFloat(dayCount) : 0
    }

    private var contentWidth: CGFloat {
        TimeGrid.eventColumnContentWidth(columnWidth)
    }

    func x(forDay index: Int) -> CGFloat {
        gutterWidth + CGFloat(index) * columnWidth
    }

    func columnRect(forDay index: Int) -> CGRect {
        CGRect(x: x(forDay: index), y: 0, width: columnWidth, height: grid.dayHeight)
    }

    /// The block's frame, inset a point so neighbours do not touch.
    func rect(for block: GridLayout.Block) -> CGRect {
        rect(dayIndex: block.dayIndex, frame: block.frame)
    }

    /// Where a task block was before the scheduler moved it.
    func rect(for slot: LayoutTransition.Slot) -> CGRect {
        rect(dayIndex: slot.dayIndex, frame: slot.frame)
    }

    private func rect(dayIndex: Int, frame: LayoutFrame<String>) -> CGRect {
        let bounds = frame.horizontalBounds(in: Double(contentWidth))
        let rows = Self.rows(startMinute: frame.startMinute, endMinute: frame.endMinute, grid: grid)
        return CGRect(x: x(forDay: dayIndex) + CGFloat(bounds.x), y: rows.lowerBound,
                      width: CGFloat(bounds.width), height: rows.upperBound - rows.lowerBound)
    }

    func rect(dayIndex: Int, column: Int, columnCount: Int, startMinute: Int, endMinute: Int,
              widthFraction: Double = 1, leadingFraction: Double = 0) -> CGRect {
        let width = contentWidth * CGFloat(widthFraction) / CGFloat(max(columnCount, 1))
        let x = x(forDay: dayIndex) + contentWidth * CGFloat(leadingFraction) + CGFloat(column) * width
        let rows = Self.rows(startMinute: startMinute, endMinute: endMinute, grid: grid)
        let inset = min(1, width / 4)
        return CGRect(x: x + inset, y: rows.lowerBound, width: width - 2 * inset, height: rows.upperBound - rows.lowerBound)
    }

    /// Top and bottom of a block's frame. They follow from the grid alone, not from the view's
    /// width, so `AppModel.startJump` can tell which blocks the scrolled grid is showing.
    static func rows(startMinute: Int, endMinute: Int, grid: TimeGrid) -> ClosedRange<CGFloat> {
        let top = CGFloat(grid.y(forMinute: startMinute)) + 0.5
        let height = CGFloat(grid.y(forMinute: endMinute) - grid.y(forMinute: startMinute))
        return top...(top + max(height - 1, 4))
    }

    /// A free gap spans the same content area as the blocks, with a slightly larger inset.
    func rect(for gap: GridLayout.Gap) -> CGRect {
        let y = grid.y(forMinute: gap.startMinute)
        let height = grid.y(forMinute: gap.endMinute) - y
        let inset = min(3, contentWidth / 4)
        return CGRect(x: x(forDay: gap.dayIndex) + inset, y: y + 1, width: contentWidth - 2 * inset, height: max(height - 2, 2))
    }

    func gap(at point: CGPoint, in layout: GridLayout) -> GridLayout.Gap? {
        guard let day = dayIndex(atX: point.x), layout.gapsByDay.indices.contains(day) else { return nil }
        return layout.gapsByDay[day].first { rect(for: $0).contains(point) }
    }

    func dayIndex(atX x: CGFloat) -> Int? {
        guard x >= gutterWidth, columnWidth > 0 else { return nil }
        let index = Int((x - gutterWidth) / columnWidth)
        return index < dayCount ? index : nil
    }

    /// The topmost block under `point`, if any.
    func block(at point: CGPoint, in layout: GridLayout) -> GridLayout.Block? {
        guard let day = dayIndex(atX: point.x), layout.blocksByDay.indices.contains(day) else { return nil }
        return layout.blocksByDay[day].last { rect(for: $0).contains(point) }
    }
}
