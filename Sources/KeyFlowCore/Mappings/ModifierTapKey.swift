import Foundation

/// A modifier key a shortcut can use on its own. Left and right are different
/// keys; fn and Caps Lock are left out because macOS gives them other jobs.
public enum ModifierTapKey: UInt16, CaseIterable, Identifiable, Sendable {
    case leftCommand = 55
    case rightCommand = 54
    case leftOption = 58
    case rightOption = 61
    case leftControl = 59
    case rightControl = 62
    case leftShift = 56
    case rightShift = 60

    public var id: UInt16 { rawValue }
    public var keyCode: UInt16 { rawValue }

    public var displayName: String {
        switch self {
        case .leftCommand: "Left ⌘"
        case .rightCommand: "Right ⌘"
        case .leftOption: "Left ⌥"
        case .rightOption: "Right ⌥"
        case .leftControl: "Left ⌃"
        case .rightControl: "Right ⌃"
        case .leftShift: "Left ⇧"
        case .rightShift: "Right ⇧"
        }
    }

    /// The key's name for a menu: its symbol followed by the word on the key.
    public var menuTitle: String {
        switch self {
        case .leftCommand, .rightCommand: "\(displayName) Command"
        case .leftOption, .rightOption: "\(displayName) Option"
        case .leftControl, .rightControl: "\(displayName) Control"
        case .leftShift, .rightShift: "\(displayName) Shift"
        }
    }
}

extension TriggerKind {
    /// Triggers the keyboard event tap recognizes: chords and modifier taps.
    /// Both belong to the shortcut list and share the keyboard action library.
    public var isKeyboardFamily: Bool {
        self == .keyboard || self == .modifierTap
    }
}

extension TriggerDefinition {
    /// One modifier key pressed and released on its own, once or twice.
    public static func modifierTap(_ key: ModifierTapKey, count: Int = 1) -> TriggerDefinition {
        TriggerDefinition(kind: .modifierTap, keyCode: key.keyCode, tapCount: count)
    }

    /// The tapped modifier, or nil for other kinds and unusable key codes.
    public var modifierTapKey: ModifierTapKey? {
        guard kind == .modifierTap else { return nil }
        return keyCode.flatMap(ModifierTapKey.init(rawValue:))
    }

    var modifierTapDisplayName: String {
        guard let key = modifierTapKey else { return kind.displayName }
        return (tapCount == 2 ? "Double-Tap " : "Tap ") + key.displayName
    }

    /// What is wrong with a modifier-tap trigger; nil when it is usable.
    var modifierTapIssue: MappingValidationError? {
        guard kind == .modifierTap else { return nil }
        guard modifierTapKey != nil, modifiers.isEmpty else { return .invalidModifierTapKey }
        return tapCount == 1 || tapCount == 2 ? nil : .invalidTapCount
    }
}

extension Mapping {
    /// Repeating while held needs a held chord KeyFlow keeps to itself and an
    /// action that is itself a key press.
    public var canRepeatWhileHeld: Bool {
        trigger.kind == .keyboard && action.kind == .sendKeystroke && consumesKeyboardInput
    }

    /// Finishes an edit: stamps it, and forgets a repeat choice that the new
    /// trigger, action, or reservation no longer allows.
    public mutating func finishEdit(at date: Date = .now) {
        if !canRepeatWhileHeld { repeatsWhileHeld = nil }
        updatedAt = date
    }
}
