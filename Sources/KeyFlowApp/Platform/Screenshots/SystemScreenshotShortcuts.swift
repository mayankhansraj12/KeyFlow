import Foundation

/// A key press that triggers a macOS screenshot. `modifierFlags` uses the
/// device-independent flag bits that CGEventFlags and the symbolic hot-key
/// preferences share (shift 0x20000, control 0x40000, option 0x80000,
/// command 0x100000, fn 0x800000).
struct ScreenshotKeyCombination: Equatable, Sendable {
    let keyCode: UInt16
    let modifierFlags: UInt64
}

enum SystemScreenshotShortcut: Equatable, Sendable {
    case available(ScreenshotKeyCombination)
    /// Turned off or left without a key in System Settings; posting the default
    /// keys would type them into the front application instead.
    case disabled
}

/// Reads the user's screenshot shortcuts from the symbolic hot-key preferences.
enum SystemScreenshotShortcuts {
    /// "Save picture of screen as a file" (⌘⇧3).
    static let fullScreenHotKeyID = "28"
    /// "Save picture of selected area as a file" (⌘⇧4).
    static let selectionHotKeyID = "30"

    static let commandShiftFlags: UInt64 = 0x12_0000
    static let defaultFullScreen = ScreenshotKeyCombination(keyCode: 20, modifierFlags: commandShiftFlags)
    static let defaultSelection = ScreenshotKeyCombination(keyCode: 21, modifierFlags: commandShiftFlags)

    private static let modifierMask: UInt64 = 0x9E_0000
    private static let unassignedKeyCode = 0xFFFF

    static func current(interactive: Bool) -> SystemScreenshotShortcut {
        let hotKeys =
            CFPreferencesCopyValue(
                "AppleSymbolicHotKeys" as CFString,
                "com.apple.symbolichotkeys" as CFString,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            ) as? [String: Any]
        return resolve(hotKeys: hotKeys, interactive: interactive)
    }

    static func resolve(hotKeys: [String: Any]?, interactive: Bool) -> SystemScreenshotShortcut {
        let fallback = interactive ? defaultSelection : defaultFullScreen
        let identifier = interactive ? selectionHotKeyID : fullScreenHotKeyID
        guard let entry = hotKeys?[identifier] as? [String: Any] else { return .available(fallback) }
        if let enabled = entry["enabled"] as? Bool, !enabled { return .disabled }
        guard
            let value = entry["value"] as? [String: Any],
            let parameters = value["parameters"] as? [Int],
            parameters.count >= 3
        else { return .available(fallback) }
        let keyCode = parameters[1]
        guard keyCode >= 0, keyCode < unassignedKeyCode else { return .disabled }
        let flags = UInt64(clamping: max(parameters[2], 0)) & modifierMask
        return .available(ScreenshotKeyCombination(keyCode: UInt16(keyCode), modifierFlags: flags))
    }
}
