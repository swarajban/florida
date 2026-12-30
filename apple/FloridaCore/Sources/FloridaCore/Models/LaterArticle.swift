import Foundation

public enum LaterContentResponse: Decodable, Sendable {
    case ready(LaterArticle), pending, unavailable

    private enum Keys: String, CodingKey { case status }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        switch try container.decode(String.self, forKey: .status) {
        case "ready": self = .ready(try LaterArticle(from: decoder))
        case "pending": self = .pending
        default: self = .unavailable
        }
    }
}

public struct LaterArticle: Codable, Sendable {
    public struct Run: Codable, Sendable {
        public let text: String
        public let bold: Bool?
        public let italic: Bool?
        public let code: Bool?
        public let href: String?
    }

    public struct Block: Codable, Sendable {
        public enum Kind: String, Codable, Sendable { case heading, paragraph, quote, listItem, code, divider }
        public let type: String
        public let level: Int?
        public let ordered: Bool?
        public let index: Int?
        public let runs: [Run]
        public var kind: Kind? { Kind(rawValue: type) }
    }

    public let itemId: String
    public let title: String
    public let author: String?
    public let site: String
    public let publishedAt: Date?
    public let wordCount: Int
    public let version: String
    public let blocks: [Block]
}

extension LaterArticle.Block {
    private enum CodingKeys: String, CodingKey { case type, level, ordered, index, runs }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        let kind = Kind(rawValue: type)
        level = kind == .heading ? try container.decodeIfPresent(Int.self, forKey: .level) : nil
        ordered = kind == .listItem ? try container.decodeIfPresent(Bool.self, forKey: .ordered) : nil
        index = kind == .listItem ? try container.decodeIfPresent(Int.self, forKey: .index) : nil
        runs = kind == nil ? [] : try container.decodeIfPresent([LaterArticle.Run].self, forKey: .runs) ?? []
    }
}

extension LaterArticle {
    public var isReadable: Bool {
        blocks.contains { block in
            block.kind != nil && block.kind != .divider &&
                block.runs.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }
}
