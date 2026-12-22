import KeyFlowCore

/// How a shortcut is doing, in the words and tone the Shortcuts page shows.
enum ShortcutStatus: Equatable {
    /// Still being set up: no application or no trigger yet. Neutral, not a warning.
    case incomplete
    case conflict
    /// Another shortcut uses a tap or double tap of the same modifier key.
    case tapConflict
    case invalid(String)
    case off
    case on

    var badgeText: String {
        switch self {
        case .incomplete: "Set Up"
        case .conflict, .tapConflict: "Conflict"
        case .invalid: "Needs Attention"
        case .off: "Off"
        case .on: "On"
        }
    }

    var tone: KFStatusTone {
        switch self {
        case .incomplete, .off: .neutral
        case .conflict, .tapConflict, .invalid: .caution
        case .on: .positive
        }
    }

    /// Guidance shown under the row, if any.
    var message: String? {
        switch self {
        case .incomplete: "Choose what it does and what triggers it to finish setting this up."
        case .conflict: "Another shortcut that is turned on uses the same keys."
        case .tapConflict:
            "Another shortcut that is turned on uses this key. A key can have a tap or a double tap, not both."
        case let .invalid(reason): reason
        case .off, .on: nil
        }
    }
}

/// Pure presentation decisions for one shortcut, kept out of the views so
/// they can be tested without rendering.
@MainActor
enum ShortcutPresentation {
    static func status(for mapping: Mapping, hasConflict: Bool) -> ShortcutStatus {
        if mapping.trigger.keyCode == nil || ActionPresentation.summary(for: mapping.action).isIncomplete {
            return .incomplete
        }
        if let error = MappingValidator.validate(mapping).first {
            return .invalid(error.localizedDescription)
        }
        if hasConflict { return mapping.trigger.kind == .modifierTap ? .tapConflict : .conflict }
        return mapping.isEnabled ? .on : .off
    }

    /// The recorded keys, or nil while none are recorded.
    static func shortcutText(for mapping: Mapping) -> String? {
        mapping.trigger.keyCode == nil ? nil : mapping.trigger.localizedName
    }

    /// Whether Open Now can run this shortcut's action safely.
    static func canOpenNow(_ mapping: Mapping, hasConflict: Bool) -> Bool {
        MappingValidator.validate(mapping).isEmpty && !hasConflict
    }
}
