import CoreGraphics
import KeyFlowCore

extension KeyboardEngine {
    /// Hyper is down when macOS reports the remapped F18 or Caps Lock itself
    /// as held; either one is enough, so a mapping difference can't stick it.
    static let physicalHyperKeyIsDown: @Sendable () -> Bool = {
        CGEventSource.keyState(.hidSystemState, key: CGKeyCode(HyperKeySettings.keyCode))
            || CGEventSource.keyState(.hidSystemState, key: CGKeyCode(HyperKeySettings.capsLockKeyCode))
    }

    /// Escape for a Hyper tap, tagged so KeyFlow ignores it and it never
    /// counts toward the emergency pause.
    static func postEscape(marker: Int64) {
        guard let source = CGEventSource(stateID: .privateState),
            let down = CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: false)
        else { return }
        for event in [down, up] {
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: marker)
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
