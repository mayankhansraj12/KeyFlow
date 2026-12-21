import SwiftUI

/// The pages of the main window, in sidebar order.
enum MainSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case overview
    case shortcuts
    case hyperKey
    case windowLayouts
    case sequences
    case gestures
    case soundBar
    case windowSwitcher
    case customGestures
    case calibration
    case general
    case permissions
    case configuration
    case activity
    case updates
    case about

    enum Group: String, CaseIterable, Sendable {
        case none = ""
        case keyboard = "Keyboard"
        case trackpad = "Trackpad"
        case keyFlow = "KeyFlow"
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .shortcuts: "Shortcuts"
        case .hyperKey: "Hyper Key"
        case .windowLayouts: "Window Layouts"
        case .sequences: "Sequences"
        case .gestures: "Gestures"
        case .soundBar: "Sound Bar"
        case .windowSwitcher: "Window Switcher"
        case .customGestures: "Custom Gestures"
        case .calibration: "Calibration"
        case .general: "General"
        case .permissions: "Permissions"
        case .configuration: "Backups and Transfer"
        case .activity: "Activity"
        case .updates: "Updates"
        case .about: "About"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .shortcuts: "keyboard"
        case .hyperKey: "capslock"
        case .windowLayouts: "rectangle.split.2x1"
        case .sequences: "list.number"
        case .gestures: "hand.tap"
        case .soundBar: "speaker.wave.2"
        case .windowSwitcher: "rectangle.3.group"
        case .customGestures: "hand.draw"
        case .calibration: "scope"
        case .general: "gearshape"
        case .permissions: "lock.shield"
        case .configuration: "externaldrive.badge.timemachine"
        case .activity: "clock.arrow.circlepath"
        case .updates: "arrow.down.circle"
        case .about: "info.circle"
        }
    }

    var group: Group {
        switch self {
        case .overview: .none
        case .shortcuts, .hyperKey, .windowLayouts, .sequences: .keyboard
        case .gestures, .soundBar, .windowSwitcher, .customGestures, .calibration: .trackpad
        case .general, .permissions, .configuration, .activity, .updates, .about: .keyFlow
        }
    }

    /// ⌘1–⌘9 go to the first nine pages.
    var keyboardShortcutDigit: Character? {
        guard let index = Self.allCases.firstIndex(of: self), index < 9 else { return nil }
        return Character(String(index + 1))
    }

    /// Pages that only edit the configuration are unavailable while it is
    /// read-only, so no edit is silently discarded.
    var requiresEditableConfiguration: Bool {
        switch self {
        case .shortcuts, .hyperKey, .windowLayouts, .sequences, .gestures, .soundBar, .windowSwitcher: true
        default: false
        }
    }

    static func sections(in group: Group) -> [MainSection] {
        allCases.filter { $0.group == group }
    }
}
