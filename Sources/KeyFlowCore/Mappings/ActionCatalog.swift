import Foundation

/// Where an action can be triggered from.
public enum ActionTriggerFamily: String, CaseIterable, Sendable {
    /// A keyboard shortcut.
    case keyboard
    /// A custom gesture that runs its action once when it is recognized.
    case discreteGesture
    /// A gesture that streams movement, such as a volume sweep.
    case continuousGesture
    /// The interactive window switcher's two-axis gesture.
    case windowSwitcherGesture
    /// One step of a named sequence; sequences can't contain sequences.
    case sequenceStep
}

/// How an action is grouped in the action menu.
public enum ActionCategory: String, CaseIterable, Sendable {
    case apps
    case keyboard
    case windows
    case media
    case system
    case screenshots
    case automation
    case gestures

    public var displayName: String {
        switch self {
        case .apps: "Apps, Files, and Links"
        case .keyboard: "Keyboard"
        case .windows: "Windows"
        case .media: "Media"
        case .system: "System"
        case .screenshots: "Screenshots"
        case .automation: "Automation"
        case .gestures: "Gesture Only"
        }
    }
}

/// The argument an action needs, which decides the editor control.
public enum ActionArgumentKind: Sendable {
    case none
    case application
    case keystroke
    case link
    case file
    case mediaCommand
    case systemCommand
    case shortcut
    case windowLayout
    case text
    case sequence
}

/// Everything KeyFlow knows about one action kind.
public struct ActionDescriptor: Sendable {
    public let kind: ActionKind
    public let category: ActionCategory
    public let symbolName: String
    public let argument: ActionArgumentKind
    public let families: Set<ActionTriggerFamily>

    public var isRetired: Bool { families.isEmpty }
}

/// The single list of actions. Pickers, validation, and gesture coding read it,
/// so a new action never needs another switch elsewhere.
public enum ActionCatalog {
    private static let oneShot: Set<ActionTriggerFamily> = [.keyboard, .discreteGesture, .sequenceStep]

    public static let descriptors: [ActionDescriptor] = [
        .init(
            kind: .launchApplication, category: .apps, symbolName: "app.badge", argument: .application,
            families: oneShot),
        .init(kind: .openFile, category: .apps, symbolName: "folder", argument: .file, families: oneShot),
        .init(kind: .openLink, category: .apps, symbolName: "link", argument: .link, families: oneShot),
        .init(
            kind: .sendKeystroke, category: .keyboard, symbolName: "keyboard", argument: .keystroke,
            families: oneShot),
        .init(kind: .insertText, category: .keyboard, symbolName: "text.cursor", argument: .text, families: oneShot),
        .init(
            kind: .windowLayout, category: .windows, symbolName: "rectangle.split.2x1", argument: .windowLayout,
            families: oneShot),
        .init(kind: .playPause, category: .media, symbolName: "playpause.fill", argument: .none, families: oneShot),
        .init(
            kind: .mediaControl, category: .media, symbolName: "forward.fill", argument: .mediaCommand,
            families: oneShot),
        .init(
            kind: .toggleMute, category: .media, symbolName: "speaker.slash.fill", argument: .none,
            families: oneShot),
        .init(
            kind: .volumeUp, category: .media, symbolName: "speaker.plus.fill", argument: .none,
            families: [.discreteGesture, .continuousGesture]),
        .init(
            kind: .volumeDown, category: .media, symbolName: "speaker.minus.fill", argument: .none,
            families: [.discreteGesture, .continuousGesture]),
        .init(
            kind: .systemControl, category: .system, symbolName: "gearshape", argument: .systemCommand,
            families: oneShot),
        .init(
            kind: .captureScreenshot, category: .screenshots, symbolName: "camera.viewfinder", argument: .none,
            families: oneShot),
        .init(
            kind: .captureSelectionScreenshot, category: .screenshots, symbolName: "rectangle.dashed",
            argument: .none, families: oneShot),
        .init(
            kind: .runShortcut, category: .automation, symbolName: "square.stack.3d.forward.dottedline",
            argument: .shortcut, families: oneShot),
        .init(
            kind: .runSequence, category: .automation, symbolName: "list.number", argument: .sequence,
            families: [.keyboard, .discreteGesture]),
        .init(
            kind: .windowSwitcher, category: .gestures, symbolName: "rectangle.3.group", argument: .none,
            families: [.windowSwitcherGesture]),
        // Retired: decodable so old files load, but never offered or run.
        .init(kind: .openURL, category: .apps, symbolName: "link", argument: .link, families: []),
        .init(kind: .typeText, category: .keyboard, symbolName: "text.badge.xmark", argument: .none, families: []),
    ]

    public static func descriptor(for kind: ActionKind) -> ActionDescriptor {
        descriptorsByKind[kind]
            ?? ActionDescriptor(
                kind: kind, category: .apps, symbolName: "questionmark", argument: .none, families: [])
    }

    /// The actions offered for `family`, in menu order.
    public static func actions(for family: ActionTriggerFamily) -> [ActionKind] {
        descriptors.filter { $0.families.contains(family) }.map(\.kind)
    }

    public static func allows(_ kind: ActionKind, in family: ActionTriggerFamily) -> Bool {
        descriptor(for: kind).families.contains(family)
    }

    private static let descriptorsByKind: [ActionKind: ActionDescriptor] = Dictionary(
        uniqueKeysWithValues: descriptors.map { ($0.kind, $0) })
}

/// Checks an action's argument against its kind.
public enum ActionArgumentValidator {
    public static let maximumLinkLength = 2_048

    /// Nil when the argument is acceptable.
    public static func issue(for action: ActionDefinition) -> MappingValidationError? {
        let value = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
        if action.keyStroke != nil, action.kind != .sendKeystroke {
            return .unexpectedKeystroke
        }
        switch action.kind {
        case .launchApplication:
            return value.isEmpty ? .missingApplication : nil
        case .sendKeystroke:
            guard let keyStroke = action.keyStroke else { return .missingKeystroke }
            return keyStroke.isSendable ? nil : .invalidKeystroke
        case .openLink:
            return isOpenableLink(value) ? nil : .invalidLink
        case .openFile:
            return value.hasPrefix("/") && !value.contains("\0") ? nil : .invalidFilePath
        case .mediaControl:
            return MediaCommand(rawValue: value) == nil ? .invalidCommand : nil
        case .systemControl:
            return SystemCommand(rawValue: value) == nil ? .invalidCommand : nil
        case .windowLayout:
            return WindowLayout(rawValue: value) == nil ? .invalidCommand : nil
        case .runShortcut:
            return value.isEmpty ? .missingActionValue : nil
        case .runSequence:
            return UUID(uuidString: value) == nil ? .missingActionValue : nil
        case .insertText:
            return action.value.isEmpty || action.value.count > InsertTextChunker.maximumLength
                ? .invalidText : nil
        case .openURL, .typeText, .volumeUp, .volumeDown, .toggleMute, .playPause, .captureScreenshot,
            .captureSelectionScreenshot, .windowSwitcher:
            return nil
        }
    }

    /// Any URL with a scheme except `file` and `javascript`, up to 2,048 bytes.
    public static func isOpenableLink(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= maximumLinkLength,
            let colon = value.firstIndex(of: ":")
        else { return false }
        let scheme = value[..<colon].lowercased()
        guard let first = scheme.first, first.isLetter,
            scheme.allSatisfy({ $0.isLetter || $0.isNumber || "+-.".contains($0) })
        else { return false }
        return scheme != "file" && scheme != "javascript" && !value.contains(where: \.isWhitespace)
    }
}
