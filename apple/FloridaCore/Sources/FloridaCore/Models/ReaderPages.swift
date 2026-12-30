public struct ReaderPages: Sendable {
    public let starts: [Int]
    private let length: Int

    public init(starts: [Int], length: Int) {
        self.starts = starts
        self.length = length
    }

    public func spread(containing position: Int, columns: Int) -> Range<Int> {
        let columns = max(columns, 1)
        let page = starts.lastIndex { $0 <= position } ?? 0
        let first = page / columns * columns
        return first..<min(first + columns, starts.count)
    }

    public func turn(from position: Int, by direction: Int, columns: Int) -> Int? {
        let visible = spread(containing: position, columns: columns)
        let target = direction < 0 ? visible.lowerBound - max(columns, 1) : visible.upperBound
        return starts.indices.contains(target) ? starts[target] : nil
    }

    public func percent(at position: Int, columns: Int) -> Int {
        if !starts.isEmpty && spread(containing: position, columns: columns).upperBound == starts.count { return 100 }
        guard length > 0 else { return 0 }
        return Int(Double(min(max(position, 0), length)) / Double(length) * 100)
    }
}
