import Foundation

public struct ReaderSpread: Equatable, Sendable {
    public let columns: Int
    public let pageSize: CGSize
    public let gutter: CGFloat

    public init(viewport: CGSize, typeSize: CGFloat, margins: Int) {
        let inset = [CGFloat(36), 56, 80][min(2, max(0, margins))]
        gutter = max(68, inset * 1.4)
        let available = viewport.width - inset * 2
        columns = available >= max(440, typeSize * 22) * 2 + gutter ? 2 : 1
        let width = (available - CGFloat(columns - 1) * gutter) / CGFloat(columns)
        pageSize = CGSize(width: max(1, floor(min(width, typeSize * 32))),
                          height: max(1, floor(viewport.height)))
    }
}

public struct ReaderSwipe: Sendable {
    private var x = 0.0
    private var y = 0.0
    private var turned = false

    public init() {}

    public mutating func consume(dx: Double, dy: Double) -> Int? {
        guard !turned else { return nil }
        x += dx
        y += dy
        let distance = abs(x) > abs(y) ? x : y
        guard abs(distance) >= 52 else { return nil }
        turned = true
        return distance < 0 ? 1 : -1
    }
}
