import Foundation

public enum MenuBarIconStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case touch
    case pointer
    case pointUp
    case cursorClick
    case cursorRays

    // Retained only so schema 19 configurations can still be decoded before
    // the migrator replaces these unrelated choices with the touch mark.
    case command
    case keyboard
    case controls

    public static let selectableCases: [MenuBarIconStyle] = [
        .touch,
        .pointer,
        .pointUp,
        .cursorClick,
        .cursorRays,
    ]

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .touch: "Touch"
        case .pointer: "Point"
        case .pointUp: "Point Up"
        case .cursorClick: "Click"
        case .cursorRays: "Cursor"
        case .command: "Command"
        case .keyboard: "Keyboard"
        case .controls: "Controls"
        }
    }

    public var systemSymbolName: String {
        switch self {
        case .touch: "hand.tap.fill"
        case .pointer: "hand.point.up.left.fill"
        case .pointUp: "hand.point.up.fill"
        case .cursorClick: "cursorarrow.click.2"
        case .cursorRays: "cursorarrow.rays"
        case .command: "command.circle.fill"
        case .keyboard: "keyboard"
        case .controls: "slider.horizontal.3"
        }
    }
}

public struct ApplicationPreferences: Codable, Equatable, Sendable {
    public var hideFromDock: Bool
    public var menuBarIconStyle: MenuBarIconStyle
    /// Pressing Escape five times within two seconds pauses KeyFlow (schema 25).
    public var emergencyPauseEnabled: Bool
    /// Gaps and repeat behavior for Move Window actions (schema 26).
    public var windowManagement: WindowManagementSettings
    /// Bundle identifiers of apps where KeyFlow pauses itself (schema 26).
    public var suspendedApplications: [String]
    /// Named sequences and the keyflow:// link switch (schema 27).
    public var automation: AutomationSettings
    /// Caps Lock as the ✦ Hyper modifier (schema 28).
    public var hyperKey: HyperKeySettings

    public init(
        hideFromDock: Bool = false,
        menuBarIconStyle: MenuBarIconStyle = .touch,
        emergencyPauseEnabled: Bool = true,
        windowManagement: WindowManagementSettings = .default,
        suspendedApplications: [String] = [],
        automation: AutomationSettings = .default,
        hyperKey: HyperKeySettings = .default
    ) {
        self.hideFromDock = hideFromDock
        self.menuBarIconStyle = menuBarIconStyle
        self.emergencyPauseEnabled = emergencyPauseEnabled
        self.windowManagement = windowManagement
        self.suspendedApplications = suspendedApplications
        self.automation = automation
        self.hyperKey = hyperKey
    }

    public static let `default` = ApplicationPreferences()

    private enum CodingKeys: String, CodingKey {
        case hideFromDock
        case menuBarIconStyle
        case emergencyPauseEnabled
        case windowManagement
        case suspendedApplications
        case automation
        case hyperKey
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hideFromDock = try container.decodeIfPresent(Bool.self, forKey: .hideFromDock) ?? false
        menuBarIconStyle =
            try container.decodeIfPresent(MenuBarIconStyle.self, forKey: .menuBarIconStyle)
            ?? .touch
        emergencyPauseEnabled = try container.decodeIfPresent(Bool.self, forKey: .emergencyPauseEnabled) ?? true
        windowManagement =
            (try? container.decodeIfPresent(WindowManagementSettings.self, forKey: .windowManagement)) ?? nil
            ?? .default
        suspendedApplications = Array(
            ((try? container.decodeIfPresent([String].self, forKey: .suspendedApplications)) ?? nil ?? [])
                .prefix(ApplicationContextTable.maximumSuspendedApplications))
        automation = (try? container.decodeIfPresent(AutomationSettings.self, forKey: .automation)) ?? nil ?? .default
        hyperKey = (try? container.decodeIfPresent(HyperKeySettings.self, forKey: .hyperKey)) ?? nil ?? .default
    }
}
