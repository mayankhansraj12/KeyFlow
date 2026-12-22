import CoreGraphics
import Foundation
import KeyFlowCore

/// Sends one key press: key down then key up, never held.
@MainActor
protocol KeystrokePosting: AnyObject {
    func post(_ keyStroke: KeyStroke) -> Bool
}

/// Posts marker-tagged events from a private event source, with flags set to
/// exactly the stored modifiers, so modifiers still held from the trigger do
/// not leak into the keys sent and KeyFlow never re-triggers on its own output.
@MainActor
final class SystemKeystrokePoster: KeystrokePosting {
    private let syntheticMarker: Int64

    init(syntheticMarker: Int64) {
        self.syntheticMarker = syntheticMarker
    }

    func post(_ keyStroke: KeyStroke) -> Bool {
        Self.post(keyStroke, marker: syntheticMarker)
    }

    /// Also used off the main actor by the keyboard engine, for the repeats of
    /// a held shortcut.
    @discardableResult
    nonisolated static func post(_ keyStroke: KeyStroke, marker: Int64) -> Bool {
        guard keyStroke.isSendable,
            let source = CGEventSource(stateID: .privateState),
            let down = CGEvent(keyboardEventSource: source, virtualKey: keyStroke.keyCode, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: keyStroke.keyCode, keyDown: false)
        else { return false }
        let flags = keyStroke.modifiers.cgEventFlags
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: marker)
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}

extension ModifierKeys {
    var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if contains(.command) { flags.insert(.maskCommand) }
        if contains(.option) { flags.insert(.maskAlternate) }
        if contains(.control) { flags.insert(.maskControl) }
        if contains(.shift) { flags.insert(.maskShift) }
        if contains(.function) { flags.insert(.maskSecondaryFn) }
        return flags
    }
}
