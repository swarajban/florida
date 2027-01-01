import FloridaCore
import Foundation

public struct ReaderBookmark {
    private let defaults: UserDefaults
    private let positionKey: String
    public let percentKey: String

    public init(id: String, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        positionKey = "later-reader.position.\(id)"
        percentKey = "later-reader.percent.\(id)"
    }

    public var position: Int? { defaults.object(forKey: positionKey) as? Int }
    public var percent: Int? { defaults.object(forKey: percentKey) as? Int }

    public func save(position: Int, pages: ReaderPages, columns: Int) {
        guard !pages.starts.isEmpty else { return }
        defaults.set(position, forKey: positionKey)
        defaults.set(pages.percent(at: position, columns: columns), forKey: percentKey)
    }
}
