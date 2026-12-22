import Foundation

public enum MappingValidationError: LocalizedError, Equatable, Sendable {
    case missingName
    case missingKeyCode
    case shortcutRequiresModifier
    case missingActionValue
    case missingApplication
    case invalidURL
    case keyboardShortcutRequiresApplication
    case windowSwitcherRequiresHorizontalSwipe
    case horizontalSwipeRequiresWindowSwitcher
    case unsupportedTrackpadGesture
    case continuousSwipeRequiresVolumeAction
    case missingKeystroke
    case invalidKeystroke
    case unexpectedKeystroke
    case invalidLink
    case invalidFilePath
    case invalidCommand
    case missingConditionApplications
    case tooManyConditionApplications
    case invalidText
    case invalidModifierTapKey
    case invalidTapCount
    case repeatRequiresReservedKeystroke

    public var errorDescription: String? {
        switch self {
        case .missingName: "Give this mapping a name."
        case .missingKeyCode: "Record a keyboard shortcut."
        case .shortcutRequiresModifier:
            "Add ⌘, ⌃ or ⌥ to this shortcut. Only F1–F20 work on their own; other keys would stop typing in every app."
        case .missingActionValue: "Enter a value for the selected action."
        case .missingApplication: "Choose an application to open."
        case .invalidURL: "Enter a complete http or https URL."
        case .keyboardShortcutRequiresApplication:
            "Keyboard shortcuts can't run this action. Choose another action."
        case .windowSwitcherRequiresHorizontalSwipe:
            "Interactive Window Switcher requires the Four-Finger Horizontal Swipe trigger."
        case .horizontalSwipeRequiresWindowSwitcher:
            "Four-Finger Horizontal Swipe requires the Interactive Window Switcher action."
        case .unsupportedTrackpadGesture:
            "This legacy trackpad gesture is no longer supported. Convert or delete it."
        case .continuousSwipeRequiresVolumeAction:
            "Continuous four-finger swipes support Volume Up or Volume Down actions only."
        case .missingKeystroke: "Record the keys to press."
        case .invalidKeystroke: "Choose a key to press, not only modifier keys."
        case .unexpectedKeystroke: "Only Press Keys actions can store keys."
        case .invalidLink:
            "Enter a complete link such as https://example.com. File and JavaScript links aren't allowed."
        case .invalidFilePath: "Choose a file or folder to open."
        case .invalidCommand: "Choose a command."
        case .missingConditionApplications: "Choose at least one app, or let the shortcut work everywhere."
        case .tooManyConditionApplications: "Choose at most 32 apps for one shortcut."
        case .invalidText: "Enter between 1 and 2,000 characters to insert."
        case .invalidModifierTapKey: "Choose one left or right ⌘, ⌥, ⌃, or ⇧ key to tap."
        case .invalidTapCount: "Choose a tap or a double tap."
        case .repeatRequiresReservedKeystroke:
            "Repeat while held works only with Press Keys shortcuts that are reserved for KeyFlow."
        }
    }
}

public enum MappingValidator {
    public static func validate(_ mapping: Mapping) -> [MappingValidationError] {
        var errors: [MappingValidationError] = []
        if mapping.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append(.missingName)
        }
        if mapping.trigger.kind == .keyboard, mapping.trigger.keyCode == nil {
            errors.append(.missingKeyCode)
        }
        if let issue = mapping.trigger.modifierTapIssue { errors.append(issue) }
        let value = mapping.action.value.trimmingCharacters(in: .whitespacesAndNewlines)
        if mapping.trigger.kind.isKeyboardFamily, !ActionCatalog.allows(mapping.action.kind, in: .keyboard) {
            errors.append(.keyboardShortcutRequiresApplication)
        }
        if mapping.trigger.kind == .keyboard, let keyCode = mapping.trigger.keyCode,
            !KeyboardShortcutRules.isAllowed(keyCode: keyCode, modifiers: mapping.trigger.modifiers)
        {
            errors.append(.shortcutRequiresModifier)
        }
        if mapping.repeatsWhileHeld == true, !mapping.canRepeatWhileHeld {
            errors.append(.repeatRequiresReservedKeystroke)
        }
        if mapping.action.kind == .launchApplication, value.isEmpty {
            errors.append(.missingApplication)
        } else if mapping.action.kind.requiresValue && value.isEmpty {
            errors.append(.missingActionValue)
        } else if mapping.action.kind == .openURL, !isWebURL(value) {
            errors.append(.invalidURL)
        } else if let issue = ActionArgumentValidator.issue(for: mapping.action) {
            errors.append(issue)
        }
        if mapping.action.kind == .windowSwitcher, mapping.trigger.kind != .fourFingerHorizontalSwipe {
            errors.append(.windowSwitcherRequiresHorizontalSwipe)
        }
        if mapping.trigger.kind == .fourFingerHorizontalSwipe, mapping.action.kind != .windowSwitcher {
            errors.append(.horizontalSwipeRequiresWindowSwitcher)
        }
        if let condition = mapping.applicationCondition {
            let identifiers = condition.bundleIdentifiers.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if identifiers.isEmpty {
                errors.append(.missingConditionApplications)
            } else if identifiers.count > ApplicationCondition.maximumApplications {
                errors.append(.tooManyConditionApplications)
            }
        }
        if mapping.trigger.kind.isLegacyTrackpadGesture {
            errors.append(.unsupportedTrackpadGesture)
        }
        if [
            .threeFingerSwipeUp, .threeFingerSwipeDown, .fourFingerSwipeUp, .fourFingerSwipeDown,
            .fiveFingerSwipeUp, .fiveFingerSwipeDown,
        ].contains(mapping.trigger.kind),
            ![.volumeUp, .volumeDown].contains(mapping.action.kind)
        {
            errors.append(.continuousSwipeRequiresVolumeAction)
        }
        return errors
    }

    /// Mirrors the executor: the scheme comparison is case-insensitive.
    private static func isWebURL(_ value: String) -> Bool {
        guard let scheme = URL(string: value)?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }
}

/// Global shortcuts swallow their key in every application, so a shortcut must
/// carry a modifier that ordinary typing never produces. Function keys are the
/// only keys that may stand alone; Shift and fn do not count as modifiers here.
public enum KeyboardShortcutRules {
    public static let requiredModifiers: ModifierKeys = [.command, .control, .option, .hyper]

    /// Virtual key codes for F1–F20.
    public static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    public static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        functionKeyCodes.contains(keyCode)
    }

    public static func isAllowed(keyCode: UInt16, modifiers: ModifierKeys) -> Bool {
        isFunctionKey(keyCode) || !modifiers.intersection(requiredModifiers).isEmpty
    }
}

public enum MappingCollectionValidator {
    public static func conflictingMappingIDs(in mappings: [Mapping]) -> Set<UUID> {
        let candidates = mappings.filter {
            $0.isEnabled && MappingValidator.validate($0).isEmpty
        }
        var mappingsByTrigger: [TriggerDefinition: [Mapping]] = [:]
        var conflicts: Set<UUID> = []

        // Same keys conflict only when the apps they apply in overlap.
        for mapping in candidates {
            let trigger = normalized(mapping.trigger)
            for earlier in mappingsByTrigger[trigger, default: []]
            where ApplicationCondition.domainsOverlap(earlier.applicationCondition, mapping.applicationCondition) {
                conflicts.insert(earlier.id)
                conflicts.insert(mapping.id)
            }
            mappingsByTrigger[trigger, default: []].append(mapping)
        }
        return conflicts
    }

    /// A tap and a double tap of one key count as the same trigger, so a single
    /// tap never has to wait to learn whether a second one follows.
    private static func normalized(_ trigger: TriggerDefinition) -> TriggerDefinition {
        if trigger.kind == .modifierTap {
            return TriggerDefinition(kind: .modifierTap, keyCode: trigger.keyCode)
        }
        guard trigger.kind == .keyboard else {
            return TriggerDefinition(kind: trigger.kind)
        }
        return TriggerDefinition(
            kind: .keyboard,
            keyCode: trigger.keyCode,
            modifiers: trigger.modifiers.intersection(.supportedMask)
        )
    }
}
