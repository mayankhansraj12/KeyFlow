import Foundation

/// A part of the configuration that can be exported and imported on its own.
public enum ExportSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case mappings
    case gestures
    case windowSwitcher
    case applicationPreferences

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mappings: "Keyboard Shortcuts"
        case .gestures: "Gestures and Custom Gestures"
        case .windowSwitcher: "Window Switcher"
        case .applicationPreferences: "General Preferences"
        }
    }
}

/// The file KeyFlow writes when exporting: a format marker, provenance, the
/// sections it carries, and a configuration in KeyFlow's stored format.
public struct KeyFlowExportEnvelope: Codable, Sendable {
    public static let formatIdentifier = "keyflow-export-v1"

    public var format: String
    public var exportedAt: Date
    public var appVersion: String
    public var sections: [ExportSection]
    /// A stored configuration (with its own `schemaVersion`), so imports
    /// always pass through the normal migrator.
    public var configuration: PersistedJSONValue

    public init(
        format: String = formatIdentifier,
        exportedAt: Date,
        appVersion: String,
        sections: [ExportSection],
        configuration: PersistedJSONValue
    ) {
        self.format = format
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.sections = sections
        self.configuration = configuration
    }
}

/// Encoders and decoders matching the stored configuration file.
public enum KeyFlowTransferCoding {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Writes export files. Machine-specific and recovery-only data never leaves
/// the Mac: calibration, the custom screenshot folder, revisions, and stored
/// items this version can't read.
public enum ConfigurationExporter {
    public static func export(
        _ configuration: KeyFlowConfiguration,
        sections: [ExportSection],
        appVersion: String,
        now: Date = .now
    ) throws -> Data {
        let included = ExportSection.allCases.filter(sections.contains)
        let portable = portableConfiguration(configuration, sections: included)
        let encoder = KeyFlowTransferCoding.encoder()
        let stored = try KeyFlowTransferCoding.decoder().decode(
            PersistedJSONValue.self, from: encoder.encode(portable))
        let envelope = KeyFlowExportEnvelope(
            exportedAt: now, appVersion: appVersion, sections: included, configuration: stored)
        return try encoder.encode(envelope)
    }

    /// The configuration as exported: unselected sections at their defaults
    /// and machine-specific fields removed.
    public static func portableConfiguration(
        _ configuration: KeyFlowConfiguration,
        sections: [ExportSection]
    ) -> KeyFlowConfiguration {
        var portable = KeyFlowConfiguration(revision: 0)
        if sections.contains(.mappings) {
            portable.mappings = configuration.mappings
        }
        if sections.contains(.gestures) {
            var settings = configuration.gestureSettings
            settings.calibrationProfile = nil
            settings.screenshotStorage.customFolderPath = nil
            settings.preservedContent = PreservedGestureContent()
            portable.gestureSettings = settings
        }
        if sections.contains(.windowSwitcher) {
            portable.windowSwitcherPreferences = configuration.windowSwitcherPreferences
        }
        if sections.contains(.applicationPreferences) {
            portable.applicationPreferences = configuration.applicationPreferences
        }
        return portable
    }

    /// "KeyFlow Export 2026-12-11.json".
    public static func suggestedFileName(on date: Date = .now, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "KeyFlow Export %04d-%02d-%02d.json", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
