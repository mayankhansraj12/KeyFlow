/// The keys a Press Keys action sends: one key code and its modifiers.
public struct KeyStroke: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: ModifierKeys

    public init(keyCode: UInt16, modifiers: ModifierKeys) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var displayName: String { displayName(keyName: KeyCodeNames.name(for:)) }

    /// The keys, with the main one named by `keyName`.
    public func displayName(keyName: (UInt16) -> String) -> String {
        modifiers.displayName + keyName(keyCode)
    }

    /// Modifier keys on their own (⌘, ⇧, ⌥, ⌃, fn, Caps Lock) are not keys a
    /// stroke can send, and key codes outside the keyboard range are refused.
    public var isSendable: Bool {
        keyCode < 128 && !Self.modifierKeyCodes.contains(keyCode)
    }

    static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
}

/// The argument of a Media Control action, stored as its raw value.
public enum MediaCommand: String, CaseIterable, Identifiable, Sendable {
    case nextTrack
    case previousTrack
    case brightnessUp
    case brightnessDown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nextTrack: "Next Track"
        case .previousTrack: "Previous Track"
        case .brightnessUp: "Brightness Up"
        case .brightnessDown: "Brightness Down"
        }
    }

    public var symbolName: String {
        switch self {
        case .nextTrack: "forward.fill"
        case .previousTrack: "backward.fill"
        case .brightnessUp: "sun.max.fill"
        case .brightnessDown: "sun.min.fill"
        }
    }
}

/// The argument of a System Control action, stored as its raw value.
public enum SystemCommand: String, CaseIterable, Identifiable, Sendable {
    case lockScreen
    case sleepDisplay
    case missionControl
    case showDesktop
    case startScreenSaver
    case toggleMicrophoneMute
    case toggleKeepAwake

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .lockScreen: "Lock Screen"
        case .sleepDisplay: "Sleep Display"
        case .missionControl: "Mission Control"
        case .showDesktop: "Show Desktop"
        case .startScreenSaver: "Start Screen Saver"
        case .toggleMicrophoneMute: "Mute / Unmute Microphone"
        case .toggleKeepAwake: "Keep Mac Awake On / Off"
        }
    }

    public var symbolName: String {
        switch self {
        case .lockScreen: "lock.fill"
        case .sleepDisplay: "display"
        case .missionControl: "rectangle.3.group"
        case .showDesktop: "menubar.dock.rectangle"
        case .startScreenSaver: "sparkles.tv"
        case .toggleMicrophoneMute: "mic.slash.fill"
        case .toggleKeepAwake: "cup.and.saucer.fill"
        }
    }
}
