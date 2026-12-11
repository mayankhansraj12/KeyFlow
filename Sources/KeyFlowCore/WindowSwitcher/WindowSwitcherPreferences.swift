import Foundation

public enum WindowSwitcherCardSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case compact
    case balanced
    case large

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .compact: "Compact"
        case .balanced: "Balanced"
        case .large: "Large"
        }
    }
}

public enum WindowSwitcherPreviewStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case fullWindow
    case edgeToEdge

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fullWindow: "Full Window"
        case .edgeToEdge: "Fill Card"
        }
    }
}

public enum WindowSwitcherAccent: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case blue
    case indigo
    case purple
    case green
    case orange
    case pink

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "System"
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .purple: "Purple"
        case .green: "Green"
        case .orange: "Orange"
        case .pink: "Pink"
        }
    }
}

public enum OverlayTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

public enum OverlaySurfaceStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case frosted
    case solid

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .frosted: "Frosted"
        case .solid: "Solid"
        }
    }
}

public enum OverlayBackgroundColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case graphite
    case midnight
    case light
    case accent

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "System"
        case .graphite: "Graphite"
        case .midnight: "Midnight"
        case .light: "Light"
        case .accent: "Accent"
        }
    }
}

public struct PersistedRGBAColor: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
        self.alpha = min(max(alpha, 0), 1)
    }
}

public struct OverlayAppearancePreferences: Codable, Equatable, Sendable {
    public var theme: OverlayTheme
    public var surfaceStyle: OverlaySurfaceStyle
    public var backgroundColor: OverlayBackgroundColor
    public var accent: WindowSwitcherAccent
    public var customAccentColor: PersistedRGBAColor?
    public var backgroundOpacity: Double
    public var cornerRadius: Double
    public var showsBorder: Bool

    public init(
        theme: OverlayTheme = .system,
        surfaceStyle: OverlaySurfaceStyle = .frosted,
        backgroundColor: OverlayBackgroundColor = .system,
        accent: WindowSwitcherAccent = .system,
        customAccentColor: PersistedRGBAColor? = nil,
        backgroundOpacity: Double = 0.96,
        cornerRadius: Double = 20,
        showsBorder: Bool = true
    ) {
        self.theme = theme
        self.surfaceStyle = surfaceStyle
        self.backgroundColor = backgroundColor
        self.accent = accent
        self.customAccentColor = customAccentColor
        self.backgroundOpacity = min(max(backgroundOpacity, 0.45), 1)
        self.cornerRadius = min(max(cornerRadius, 10), 30)
        self.showsBorder = showsBorder
    }

    public static let `default` = OverlayAppearancePreferences()

    private enum CodingKeys: String, CodingKey {
        case theme
        case surfaceStyle
        case backgroundColor
        case accent
        case customAccentColor
        case backgroundOpacity
        case cornerRadius
        case showsBorder
    }

    public init(from decoder: any Decoder) throws {
        let defaults = Self.default
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            theme: try container.decodeIfPresent(OverlayTheme.self, forKey: .theme) ?? defaults.theme,
            surfaceStyle: try container.decodeIfPresent(OverlaySurfaceStyle.self, forKey: .surfaceStyle)
                ?? defaults.surfaceStyle,
            backgroundColor: try container.decodeIfPresent(OverlayBackgroundColor.self, forKey: .backgroundColor)
                ?? defaults.backgroundColor,
            accent: try container.decodeIfPresent(WindowSwitcherAccent.self, forKey: .accent) ?? defaults.accent,
            customAccentColor: try container.decodeIfPresent(PersistedRGBAColor.self, forKey: .customAccentColor),
            backgroundOpacity: try container.decodeIfPresent(Double.self, forKey: .backgroundOpacity)
                ?? defaults.backgroundOpacity,
            cornerRadius: try container.decodeIfPresent(Double.self, forKey: .cornerRadius)
                ?? defaults.cornerRadius,
            showsBorder: try container.decodeIfPresent(Bool.self, forKey: .showsBorder) ?? defaults.showsBorder
        )
    }
}

public enum WindowSwitcherWindowScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case standardApplications
    case allActiveWindows

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standardApplications: "Dock App Windows"
        case .allActiveWindows: "All Open Windows"
        }
    }
}

public struct WindowSwitcherPreferences: Codable, Equatable, Sendable {
    public var cardSize: WindowSwitcherCardSize
    public var navigationSpeed: Double
    public var windowScope: WindowSwitcherWindowScope
    public var previewStyle: WindowSwitcherPreviewStyle
    /// Legacy schema 3–12 accent. The overlay reads `appearance.accent`; this field is kept
    /// only so older files decode and the 12→13 migration can carry it into the appearance.
    public var accent: WindowSwitcherAccent
    public var showWindowTitles: Bool
    public var showApplicationIcons: Bool
    public var usePreviewBackdrop: Bool
    public var appearance: OverlayAppearancePreferences

    public init(
        cardSize: WindowSwitcherCardSize = .balanced,
        navigationSpeed: Double = 1,
        windowScope: WindowSwitcherWindowScope = .allActiveWindows,
        previewStyle: WindowSwitcherPreviewStyle = .fullWindow,
        accent: WindowSwitcherAccent = .system,
        showWindowTitles: Bool = true,
        showApplicationIcons: Bool = true,
        usePreviewBackdrop: Bool = true,
        appearance: OverlayAppearancePreferences = .default
    ) {
        self.cardSize = cardSize
        self.navigationSpeed = min(max(navigationSpeed, 0.25), 2.5)
        self.windowScope = windowScope
        self.previewStyle = previewStyle
        self.accent = accent
        self.showWindowTitles = showWindowTitles
        self.showApplicationIcons = showApplicationIcons
        self.usePreviewBackdrop = usePreviewBackdrop
        self.appearance = appearance
    }

    public static let `default` = WindowSwitcherPreferences()

    private enum CodingKeys: String, CodingKey {
        case cardSize
        case navigationSpeed
        case windowScope
        case previewStyle
        case accent
        case showWindowTitles
        case showApplicationIcons
        case usePreviewBackdrop
        case appearance
    }

    /// The first schema that stores `navigationSpeed` as a 0.25×–2.5× multiplier. Earlier
    /// schemas store a zero-to-one scale (schema 9 as named speeds).
    public static let firstMultiplierSpeedSchemaVersion = 11

    /// The speed a file of `schemaVersion` means when it stores no usable value: Standard on
    /// the legacy zero-to-one scale before schema 11, so the 10→11 migration maps it to 1×.
    public static func defaultNavigationSpeed(forSchema schemaVersion: Int) -> Double {
        schemaVersion < firstMultiplierSpeedSchemaVersion
            ? LegacyNavigationSpeed.standard.value(forSchema: schemaVersion)
            : Self.default.navigationSpeed
    }

    /// Decodes the preferences stored under `key` by a file of `schemaVersion`, or that
    /// schema's defaults when the key is absent.
    public static func decode<Key: CodingKey>(
        from container: KeyedDecodingContainer<Key>,
        forKey key: Key,
        schemaVersion: Int
    ) throws -> WindowSwitcherPreferences {
        guard container.contains(key), try !container.decodeNil(forKey: key) else {
            var preferences = Self.default
            preferences.navigationSpeed = defaultNavigationSpeed(forSchema: schemaVersion)
            return preferences
        }
        return try Self(from: container.superDecoder(forKey: key), schemaVersion: schemaVersion)
    }

    public init(from decoder: any Decoder) throws {
        try self.init(from: decoder, schemaVersion: KeyFlowConfiguration.currentSchemaVersion)
    }

    public init(from decoder: any Decoder, schemaVersion: Int) throws {
        let defaults = Self.default
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cardSize = try container.decodeIfPresent(WindowSwitcherCardSize.self, forKey: .cardSize) ?? defaults.cardSize
        if let continuousSpeed = try? container.decode(Double.self, forKey: .navigationSpeed) {
            // Migration needs the original schema-10 zero-to-one value before
            // converting it to the schema-11 multiplier range.
            navigationSpeed = continuousSpeed
        } else if let legacySpeed = try? container.decode(LegacyNavigationSpeed.self, forKey: .navigationSpeed) {
            navigationSpeed = legacySpeed.value(forSchema: schemaVersion)
        } else {
            navigationSpeed = Self.defaultNavigationSpeed(forSchema: schemaVersion)
        }
        windowScope =
            try container.decodeIfPresent(WindowSwitcherWindowScope.self, forKey: .windowScope)
            ?? defaults.windowScope
        previewStyle =
            try container.decodeIfPresent(WindowSwitcherPreviewStyle.self, forKey: .previewStyle)
            ?? defaults.previewStyle
        accent = try container.decodeIfPresent(WindowSwitcherAccent.self, forKey: .accent) ?? defaults.accent
        showWindowTitles =
            try container.decodeIfPresent(Bool.self, forKey: .showWindowTitles)
            ?? defaults.showWindowTitles
        showApplicationIcons =
            try container.decodeIfPresent(Bool.self, forKey: .showApplicationIcons)
            ?? defaults.showApplicationIcons
        usePreviewBackdrop =
            try container.decodeIfPresent(Bool.self, forKey: .usePreviewBackdrop)
            ?? defaults.usePreviewBackdrop
        appearance =
            try container.decodeIfPresent(OverlayAppearancePreferences.self, forKey: .appearance)
            ?? defaults.appearance
    }

    private enum LegacyNavigationSpeed: String, Decodable {
        case controlled
        case standard
        case fast

        /// The value on the scale `schemaVersion` stores, so migration converts it once.
        func value(forSchema schemaVersion: Int) -> Double {
            let legacyScale = schemaVersion < WindowSwitcherPreferences.firstMultiplierSpeedSchemaVersion
            switch self {
            case .controlled: return legacyScale ? 0 : 0.25
            case .standard: return legacyScale ? 0.5 : 1
            case .fast: return legacyScale ? 1 : 2.5
            }
        }
    }
}
