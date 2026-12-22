import CoreGraphics
import Foundation
import KeyFlowCore

extension KeyboardEngine {
    /// Runs the shortcut a modifier change completes. The event itself always
    /// goes on to the app, so the key keeps working as a modifier.
    func observeModifierChange(_ event: CGEvent, now: TimeInterval) {
        let input = ModifierInputEvent(flagsChanged: event, now: now)
        let fired = lock.withLock { () -> (mapping: Mapping, startedAt: Double)? in
            keyboardTrigger.handleModifier(
                input,
                index: snapshot.keyboardIndex,
                mappings: snapshot.keyboardMappings,
                isPaused: paused || suspendedHere,
                application: frontmostApplication
            ).map { (snapshot.keyboardMappings[Int($0.ruleIndex)], $0.startedAt) }
        }
        guard let fired else { return }
        // The veto asks the window server, so it runs off the tap thread, which
        // every key press system-wide waits for.
        executionQueue.async { [onMatch, modifierTapVeto] in
            let elapsed = ProcessInfo.processInfo.systemUptime - fired.startedAt
            if !modifierTapVeto.blocksTap(startedAgo: elapsed) { onMatch(fired.mapping) }
        }
    }

    /// Clicks and trackpad gestures mean a held modifier is being used with
    /// them. The generic gesture types (19, 20, and 29) don't count: resting or
    /// moving fingers on the trackpad already produces them.
    static func interruptsModifierTap(_ type: CGEventType) -> Bool {
        switch type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp: true
        default:
            switch type.rawValue {
            case 18, 30, 31, 32: true  // rotate, magnify, swipe, smart magnify
            default: false
            }
        }
    }
}

extension ModifierInputEvent {
    /// The flag bits keyboards set for one physical modifier key
    /// (`NX_DEVICE…KEYMASK` in IOKit). Software that only changes the shared
    /// ⌘, ⌥, ⌃, or ⇧ flags doesn't set them, so it can't start a tap.
    private static let deviceFlags: UInt64 = 0x207F

    private static func deviceFlag(for key: ModifierTapKey) -> UInt64 {
        switch key {
        case .leftControl: 0x1
        case .leftShift: 0x2
        case .rightShift: 0x4
        case .leftCommand: 0x8
        case .rightCommand: 0x10
        case .leftOption: 0x20
        case .rightOption: 0x40
        case .rightControl: 0x2000
        }
    }

    /// Caps Lock's on/off state is ignored; fn counts as a held modifier.
    init(flagsChanged event: CGEvent, now: TimeInterval) {
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags.rawValue
        let own = ModifierTapKey(rawValue: keyCode).map(Self.deviceFlag(for:)) ?? 0
        let others = (Self.deviceFlags | CGEventFlags.maskSecondaryFn.rawValue) & ~own
        self.init(
            keyCode: keyCode,
            isDown: flags & own != 0,
            otherModifierHeld: flags & others != 0,
            timestamp: Self.time(of: event.timestamp, now: now)
        )
    }

    /// The hardware's own time for an event, so a busy moment on the tap thread
    /// can't turn a long press into a tap. Software-made events carry no time;
    /// those, and any time that isn't from the last half minute, use `now`.
    static func time(of timestamp: CGEventTimestamp, now: TimeInterval) -> TimeInterval {
        let time = TimeInterval(timestamp) / 1_000_000_000
        return time <= now && now - time < 30 ? time : now
    }
}
