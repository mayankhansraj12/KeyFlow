import Foundation

public struct ModifierKeys: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let command = ModifierKeys(rawValue: 1 << 0)
    public static let option = ModifierKeys(rawValue: 1 << 1)
    public static let control = ModifierKeys(rawValue: 1 << 2)
    public static let shift = ModifierKeys(rawValue: 1 << 3)
    public static let function = ModifierKeys(rawValue: 1 << 4)
    /// KeyFlow's own modifier: Caps Lock held while Hyper Key is on.
    public static let hyper = ModifierKeys(rawValue: 1 << 5)

    public static let supportedMask: ModifierKeys = [.command, .option, .control, .shift, .function, .hyper]

    public var displayName: String {
        var result = contains(.hyper) ? "✦" : ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        if contains(.function) { result += "fn " }
        return result
    }
}

public enum TriggerKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case keyboard
    case swipeLeft
    case swipeRight
    case swipeUp
    case swipeDown
    case pinchIn
    case pinchOut
    case rotateLeft
    case rotateRight
    case threeFingerSwipeUp
    case threeFingerSwipeDown
    case fourFingerSwipeUp
    case fourFingerSwipeDown
    case fiveFingerSwipeUp
    case fiveFingerSwipeDown
    case fourFingerHorizontalSwipe
    case threeFingerTap
    case fourFingerTap
    case fiveFingerTap
    case threeFingerClick
    case fourFingerClick
    case fiveFingerClick
    /// A modifier key tapped or double-tapped on its own (schema 29).
    case modifierTap

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .keyboard: "Keyboard Shortcut"
        case .swipeLeft: "Trackpad Swipe Left"
        case .swipeRight: "Trackpad Swipe Right"
        case .swipeUp: "Trackpad Swipe Up"
        case .swipeDown: "Trackpad Swipe Down"
        case .pinchIn: "Trackpad Pinch In"
        case .pinchOut: "Trackpad Pinch Out"
        case .rotateLeft: "Trackpad Rotate Left"
        case .rotateRight: "Trackpad Rotate Right"
        case .threeFingerSwipeUp: "Three-Finger Swipe Up"
        case .threeFingerSwipeDown: "Three-Finger Swipe Down"
        case .fourFingerSwipeUp: "Four-Finger Swipe Up"
        case .fourFingerSwipeDown: "Four-Finger Swipe Down"
        case .fiveFingerSwipeUp: "Five-Finger Swipe Up"
        case .fiveFingerSwipeDown: "Five-Finger Swipe Down"
        case .fourFingerHorizontalSwipe: "Four-Finger Horizontal Swipe"
        case .threeFingerTap: "Three-Finger Tap"
        case .fourFingerTap: "Four-Finger Tap"
        case .fiveFingerTap: "Five-Finger Tap"
        case .threeFingerClick: "Three-Finger Click"
        case .fourFingerClick: "Four-Finger Click"
        case .fiveFingerClick: "Five-Finger Click"
        case .modifierTap: "Modifier Tap"
        }
    }

    public var isLegacyTrackpadGesture: Bool {
        switch self {
        case .swipeLeft, .swipeRight, .swipeUp, .swipeDown, .pinchIn, .pinchOut, .rotateLeft, .rotateRight: true
        default: false
        }
    }

    public var fingerCount: Int? {
        switch self {
        case .threeFingerSwipeUp, .threeFingerSwipeDown, .threeFingerTap, .threeFingerClick: 3
        case .fourFingerSwipeUp, .fourFingerSwipeDown, .fourFingerHorizontalSwipe, .fourFingerTap,
            .fourFingerClick:
            4
        case .fiveFingerSwipeUp, .fiveFingerSwipeDown, .fiveFingerTap, .fiveFingerClick: 5
        default: nil
        }
    }

    public var isClickGesture: Bool {
        switch self {
        case .threeFingerClick, .fourFingerClick, .fiveFingerClick: true
        default: false
        }
    }
}

public struct TriggerDefinition: Codable, Hashable, Sendable {
    public var kind: TriggerKind
    public var keyCode: UInt16?
    public var modifiers: ModifierKeys
    /// Taps a modifier-tap trigger needs, 1 or 2. Absent for every other kind
    /// and omitted from the stored file when nil.
    public var tapCount: Int?

    public init(kind: TriggerKind, keyCode: UInt16? = nil, modifiers: ModifierKeys = [], tapCount: Int? = nil) {
        self.kind = kind
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.tapCount = tapCount
    }

    public static let defaultKeyboard = TriggerDefinition(
        kind: .keyboard,
        keyCode: 40,
        modifiers: [.command, .option]
    )

    public var displayName: String { displayName(keyName: KeyCodeNames.name(for:)) }

    /// The trigger's name, with keys named by `keyName`.
    public func displayName(keyName: (UInt16) -> String) -> String {
        if kind == .modifierTap { return modifierTapDisplayName }
        guard kind == .keyboard else { return kind.displayName }
        guard let keyCode else { return "Record a shortcut" }
        return modifiers.displayName + keyName(keyCode)
    }
}

public enum ActionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case openURL
    case launchApplication
    case typeText
    case volumeUp
    case volumeDown
    case toggleMute
    case playPause
    case captureScreenshot
    case captureSelectionScreenshot
    case windowSwitcher
    case sendKeystroke
    case openLink
    case openFile
    case mediaControl
    case systemControl
    case runShortcut
    case windowLayout
    case runSequence
    case insertText

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openURL: "Open URL"
        case .launchApplication: "Open Application"
        case .typeText: "Type Text"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .toggleMute: "Mute / Unmute"
        case .playPause: "Play / Pause"
        case .captureScreenshot: "Screenshot"
        case .captureSelectionScreenshot: "Custom Screenshot"
        case .windowSwitcher: "Interactive Window Switcher"
        case .sendKeystroke: "Press Keys"
        case .openLink: "Open Link"
        case .openFile: "Open File or Folder"
        case .mediaControl: "Media Control"
        case .systemControl: "System Control"
        case .runShortcut: "Run Shortcut"
        case .windowLayout: "Move Window"
        case .runSequence: "Run Sequence"
        case .insertText: "Insert Text"
        }
    }

    public var valueLabel: String {
        switch self {
        case .openURL, .openLink: "Link"
        case .launchApplication: "Bundle identifier or application path"
        case .typeText: "Text"
        case .openFile: "File or folder"
        case .mediaControl, .systemControl: "Command"
        case .runShortcut: "Shortcut"
        case .windowLayout: "Layout"
        case .runSequence: "Sequence"
        case .insertText: "Text"
        case .sendKeystroke, .volumeUp, .volumeDown, .toggleMute, .playPause, .captureScreenshot,
            .captureSelectionScreenshot, .windowSwitcher:
            "No configuration required"
        }
    }

    public var example: String {
        switch self {
        case .openURL, .openLink: "https://example.com"
        case .launchApplication: "com.apple.Safari"
        case .typeText: "Text to type"
        case .openFile: "/Users/you/Documents"
        case .mediaControl: MediaCommand.nextTrack.rawValue
        case .systemControl: SystemCommand.lockScreen.rawValue
        case .runShortcut: "My Shortcut"
        case .windowLayout: WindowLayout.leftHalf.rawValue
        case .runSequence: ""
        case .insertText: "Kind regards,"
        case .sendKeystroke, .volumeUp, .volumeDown, .toggleMute, .playPause, .captureScreenshot,
            .captureSelectionScreenshot, .windowSwitcher:
            ""
        }
    }

    public var requiresValue: Bool {
        switch self {
        case .openURL, .launchApplication, .typeText, .openLink, .openFile, .mediaControl, .systemControl,
            .runShortcut, .windowLayout, .runSequence, .insertText:
            true
        case .sendKeystroke, .volumeUp, .volumeDown, .toggleMute, .playPause, .captureScreenshot,
            .captureSelectionScreenshot, .windowSwitcher:
            false
        }
    }
}

public struct ActionDefinition: Codable, Hashable, Sendable {
    public var kind: ActionKind
    public var value: String
    /// The keys a Press Keys action sends. Absent for every other kind and
    /// omitted from the stored file when nil.
    public var keyStroke: KeyStroke?

    public init(kind: ActionKind, value: String, keyStroke: KeyStroke? = nil) {
        self.kind = kind
        self.value = value
        self.keyStroke = keyStroke
    }
}

public struct Mapping: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var trigger: TriggerDefinition
    public var action: ActionDefinition
    public var consumesKeyboardInput: Bool
    public var createdAt: Date
    public var updatedAt: Date
    /// Apps the rule is limited to or excluded from; nil means everywhere.
    public var applicationCondition: ApplicationCondition?
    /// Whether a Press Keys shortcut keeps pressing its keys while held; nil
    /// means once.
    public var repeatsWhileHeld: Bool?

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = false,
        trigger: TriggerDefinition = .defaultKeyboard,
        action: ActionDefinition = .init(kind: .launchApplication, value: ""),
        consumesKeyboardInput: Bool = true,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        applicationCondition: ApplicationCondition? = nil,
        repeatsWhileHeld: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.trigger = trigger
        self.action = action
        self.consumesKeyboardInput = consumesKeyboardInput
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.applicationCondition = applicationCondition
        self.repeatsWhileHeld = repeatsWhileHeld
    }

    public static func newMapping() -> Mapping {
        Mapping(
            name: "Open Application",
            trigger: .init(kind: .keyboard),
            action: .init(kind: .launchApplication, value: "")
        )
    }
}
