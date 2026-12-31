import Foundation

public enum LaterLabels {
    public enum ValidationError: LocalizedError {
        case empty, tooLong, tooMany, invalidCharacter

        public var errorDescription: String? {
            switch self {
            case .empty: "Enter a label name."
            case .tooLong: "Use 64 characters or fewer per label."
            case .tooMany: "Use up to 20 labels per item."
            case .invalidCharacter: "Remove control characters from the label."
            }
        }
    }

    public static func normalized(_ names: [String]) throws -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        for name in names {
            let display = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !display.isEmpty else { throw ValidationError.empty }
            guard display.utf16.count <= 64 else { throw ValidationError.tooLong }
            guard !display.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
            else { throw ValidationError.invalidCharacter }
            if seen.insert(display.lowercased()).inserted {
                guard result.count < 20 else { throw ValidationError.tooMany }
                result.append(display)
            }
        }
        return result
    }
}
