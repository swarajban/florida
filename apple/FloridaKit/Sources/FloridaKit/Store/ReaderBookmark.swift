import FloridaCore
import Foundation

public struct ReaderBookmark {
    private static let lock = NSRecursiveLock()
    private static let queueKey = "later-reader.pending"
    private let id: String
    private let defaults: UserDefaults
    private var article: LaterArticle?
    private var offsets: ReaderOffsets = .mac
    private var versionKey: String { "later-reader.version.\(id)" }
    private var progressKey: String { "later-reader.progress.\(id)" }
    private var positionKey: String { "later-reader.position.\(id)" }
    private var previousKey: String { "later-reader.previous.\(id)" }
    public var percentKey: String { "later-reader.percent.\(id)" }

    public init(id: String, defaults: UserDefaults = .standard) {
        self.id = id
        self.defaults = defaults
    }

    public init(article: LaterArticle, defaults: UserDefaults = .standard) {
        self.init(id: article.itemId, defaults: defaults)
        self.article = article
        #if os(iOS)
        offsets = .phone
        #endif
    }

    init(article: LaterArticle, defaults: UserDefaults, offsets: ReaderOffsets) {
        self.init(article: article, defaults: defaults)
        self.offsets = offsets
    }

    private var version: String? { defaults.string(forKey: versionKey) }
    private var legacyPosition: Int? { defaults.object(forKey: positionKey) as? Int }
    private var progress: ReadingProgress? {
        guard let data = defaults.data(forKey: progressKey) else { return nil }
        return try? JSONCoding.decoder.decode(ReadingProgress.self, from: data)
    }

    public var position: Int? {
        Self.lock.withLock {
            guard let article else { return legacyPosition ?? progress?.position }
            if let progress, progress.version == article.version {
                return offsets.local(progress.position, in: article)
            }
            if version == nil || version == article.version { return legacyPosition }
            return defaults.dictionary(forKey: previousKey)?[article.version] as? Int
        }
    }

    public var percent: Int? { defaults.object(forKey: percentKey) as? Int }

    public func save(position: Int, pages: ReaderPages, columns: Int) {
        guard !pages.starts.isEmpty else { return }
        let percent = pages.percent(at: position, columns: columns)
        Self.lock.withLock {
            if let article {
                guard version == nil || version == article.version, progress == nil else { return }
                defaults.set(article.version, forKey: versionKey)
                if position > 0, legacyPosition == position {
                    enqueue(article, position: position, percent: percent, at: Date(timeIntervalSince1970: 0))
                    return
                }
            }
            defaults.set(position, forKey: positionKey)
            defaults.set(percent, forKey: percentKey)
        }
    }

    public func saveTurn(position: Int, pages: ReaderPages, columns: Int, now: Date = Date()) {
        guard let article, !pages.starts.isEmpty else { return }
        Self.lock.withLock {
            if let version, version != article.version {
                defaults.set([article.version: position], forKey: previousKey)
                return
            }
            let last = progress?.movedAt ?? .distantPast
            let at = last.timeIntervalSince(now) < 300 ? max(now, last.addingTimeInterval(0.002)) : now
            enqueue(article, position: position, percent: pages.percent(at: position, columns: columns), at: at)
        }
    }

    private func enqueue(_ article: LaterArticle, position: Int, percent: Int, at: Date) {
        let value = ReadingProgress(version: article.version, position: offsets.shared(position, in: article),
                                    percent: percent, movedAt: at)
        guard let data = try? JSONCoding.encoder.encode(value) else { return }
        var queue = Self.pending(defaults)
        queue[id] = data
        defaults.set(queue, forKey: Self.queueKey)
        defaults.set(article.version, forKey: versionKey)
        defaults.set(data, forKey: progressKey)
        defaults.set(position, forKey: positionKey)
        defaults.set(percent, forKey: percentKey)
    }

    static func pending(_ defaults: UserDefaults) -> [String: Data] {
        lock.withLock { defaults.dictionary(forKey: queueKey) as? [String: Data] ?? [:] }
    }

    func bindLegacy(to cachedVersion: String) {
        Self.lock.withLock {
            if version == nil, legacyPosition != nil { defaults.set(cachedVersion, forKey: versionKey) }
        }
    }

    public func reset() {
        Self.lock.withLock {
            for key in [positionKey, percentKey, progressKey, versionKey, previousKey] {
                defaults.removeObject(forKey: key)
            }
            dequeue()
        }
    }

    private func dequeue() {
        var queue = Self.pending(defaults)
        if queue.removeValue(forKey: id) != nil { defaults.set(queue, forKey: Self.queueKey) }
    }

    func reject(_ sent: Data) {
        Self.lock.withLock {
            guard Self.pending(defaults)[id] == sent else { return }
            dequeue()
            if defaults.data(forKey: progressKey) == sent { defaults.removeObject(forKey: progressKey) }
        }
    }

    func receive(_ item: LaterItem, sent: Data? = nil) {
        Self.lock.withLock {
            if let sent, Self.pending(defaults)[id] != sent { return }
            guard item.deletedAt == nil else { reset(); return }
            if let sent, item.readingProgress == nil || item.readingProgress?.version != item.contentVersion {
                reject(sent)
            }
            guard let next = item.contentVersion else { return }
            if let version, version != next {
                if let legacyPosition { defaults.set([version: legacyPosition], forKey: previousKey) }
                defaults.removeObject(forKey: positionKey)
                defaults.removeObject(forKey: percentKey)
                defaults.removeObject(forKey: progressKey)
                dequeue()
            }
            if version != next { defaults.set(next, forKey: versionKey) }
            guard let remote = item.readingProgress, remote.version == next else { return }
            let local = progress
            if let local, local.movedAt > remote.movedAt { return }
            dequeue()
            guard remote != local, let data = try? JSONCoding.encoder.encode(remote) else { return }
            defaults.set(data, forKey: progressKey)
            defaults.removeObject(forKey: positionKey)
            defaults.set(remote.percent, forKey: percentKey)
        }
    }
}
