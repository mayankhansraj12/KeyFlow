import Foundation

public struct KeyFlowConfiguration: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 26

    public var schemaVersion: Int
    public var revision: Int
    public var mappings: [Mapping]
    public var windowSwitcherPreferences: WindowSwitcherPreferences
    public var gestureSettings: GestureSettings
    public var applicationPreferences: ApplicationPreferences
    /// Migration input only (Schema 13); not persisted.
    public var overlayAppearance: OverlayAppearancePreferences

    public init(
        schemaVersion: Int = currentSchemaVersion,
        revision: Int = 0,
        mappings: [Mapping] = [],
        windowSwitcherPreferences: WindowSwitcherPreferences = .default,
        gestureSettings: GestureSettings = .default,
        applicationPreferences: ApplicationPreferences = .default,
        overlayAppearance: OverlayAppearancePreferences = .default
    ) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.mappings = mappings
        self.windowSwitcherPreferences = windowSwitcherPreferences
        self.gestureSettings = gestureSettings
        self.applicationPreferences = applicationPreferences
        self.overlayAppearance = overlayAppearance
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case revision
        case mappings
        case windowSwitcherPreferences
        case gestureSettings
        case applicationPreferences
        case overlayAppearance
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        revision = try container.decode(Int.self, forKey: .revision)
        mappings = try container.decode([Mapping].self, forKey: .mappings)
        windowSwitcherPreferences = try WindowSwitcherPreferences.decode(
            from: container, forKey: .windowSwitcherPreferences, schemaVersion: schemaVersion)
        gestureSettings = try container.decodeIfPresent(GestureSettings.self, forKey: .gestureSettings) ?? .default
        applicationPreferences =
            try container.decodeIfPresent(ApplicationPreferences.self, forKey: .applicationPreferences)
            ?? .default
        overlayAppearance =
            try container.decodeIfPresent(OverlayAppearancePreferences.self, forKey: .overlayAppearance)
            ?? .default
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(revision, forKey: .revision)
        try container.encode(mappings, forKey: .mappings)
        try container.encode(windowSwitcherPreferences, forKey: .windowSwitcherPreferences)
        try container.encode(gestureSettings, forKey: .gestureSettings)
        try container.encode(applicationPreferences, forKey: .applicationPreferences)
        // The shared top-level overlay appearance existed only in Schema 13. It
        // is still decoded so older files migrate, but it is never written.
    }
}
