import Foundation

/// Why an import file was refused before anything in it was used.
public enum ConfigurationImportError: LocalizedError, Equatable, Sendable {
    case fileTooLarge
    case nestedTooDeeply
    case notAKeyFlowExport
    case unsupportedFormat(String)
    case unsupportedSchema(Int)
    case tooManyItems
    case noSections

    public var errorDescription: String? {
        switch self {
        case .fileTooLarge: "The file is larger than 5 MB, so it isn't a KeyFlow export."
        case .nestedTooDeeply: "The file's structure is too deeply nested to be a KeyFlow export."
        case .notAKeyFlowExport: "This file isn't a KeyFlow export."
        case let .unsupportedFormat(format):
            "This export uses an unknown format (\(format)). Update KeyFlow and try again."
        case let .unsupportedSchema(schema):
            "This export was made by a newer or damaged KeyFlow (schema \(schema)). Update KeyFlow and try again."
        case .tooManyItems: "The export contains more shortcuts or gestures than KeyFlow can hold."
        case .noSections: "The export doesn't contain any settings."
        }
    }
}

/// Cheap checks run before an import file is decoded.
public enum ImportInputGuard {
    public static let maximumBytes = 5 * 1_024 * 1_024
    public static let maximumDepth = 32
    public static let maximumMappings = 1_000
    public static let maximumCustomGestures = 64

    public static func check(_ data: Data) throws {
        guard data.count <= maximumBytes else { throw ConfigurationImportError.fileTooLarge }
        guard nestingDepth(of: data) <= maximumDepth else { throw ConfigurationImportError.nestedTooDeeply }
    }

    /// The deepest array or object nesting, ignoring brackets inside strings.
    public static func nestingDepth(of data: Data) -> Int {
        var depth = 0
        var deepest = 0
        var inString = false
        var escaped = false
        for byte in data {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""): inString = true
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
                deepest = max(deepest, depth)
            case UInt8(ascii: "}"), UInt8(ascii: "]"): depth = max(0, depth - 1)
            default: break
            }
        }
        return deepest
    }
}
