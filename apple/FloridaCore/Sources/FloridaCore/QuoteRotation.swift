import Foundation

public enum QuoteRotation {
    public struct Step: Equatable, Sendable {
        public let date: Date
        public let quoteIndex: Int
    }

    private static let interval: TimeInterval = 60 * 60

    public static func steps(from now: Date, quoteCount: Int) -> [Step] {
        precondition(quoteCount > 0)
        guard quoteCount > 1 else { return [Step(date: now, quoteIndex: 0)] }

        let slot = Int(floor(now.timeIntervalSince1970 / interval))
        return (0..<24).map { offset in
            let hour = slot + offset
            let remainder = hour % quoteCount
            return Step(
                date: offset == 0 ? now : Date(timeIntervalSince1970: Double(hour) * interval),
                quoteIndex: remainder < 0 ? remainder + quoteCount : remainder
            )
        }
    }
}
