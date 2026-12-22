import CoreGraphics
import Foundation
import KeyFlowCore

/// Event types the tap observes only while a rule needs them.
struct EventInterest: OptionSet, Sendable {
    let rawValue: UInt8

    /// Modifier keys going down and up, for modifier-tap shortcuts.
    static let modifierChanges = EventInterest(rawValue: 1 << 0)

    init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    init(snapshot: RuntimeSnapshot) {
        self = snapshot.needsModifierEvents ? .modifierChanges : []
    }
}

/// Changing what a running tap observes. macOS fixes a tap's mask when it is
/// created, so the tap thread puts a new tap in place of the old one.
extension KeyboardEngine {
    static func eventMask(for interest: EventInterest) -> CGEventMask {
        var types: [UInt32] = [
            CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue,
            CGEventType.leftMouseDown.rawValue, CGEventType.leftMouseUp.rawValue,
            CGEventType.rightMouseDown.rawValue, CGEventType.rightMouseUp.rawValue,
        ]
        types += systemGestureEventTypes
        if interest.contains(.modifierChanges) { types.append(CGEventType.flagsChanged.rawValue) }
        return types.reduce(0) { $0 | CGEventMask(1) << CGEventMask($1) }
    }

    /// Asks the tap thread to match its tap to the current snapshot. Does
    /// nothing while no tap runs: a starting thread checks for itself.
    func refreshTapInterest() {
        let loop = lock.withLock { tapInterest == EventInterest(snapshot: snapshot) ? nil : runLoop }
        guard let loop else { return }
        // A block, unlike a bare stop, isn't lost while the loop is between runs.
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { CFRunLoopStop(CFRunLoopGetCurrent()) }
        CFRunLoopWakeUp(loop)
    }

    /// On the tap thread, between run-loop passes: returns the tap to use from
    /// now on. The new tap exists before the old one goes, so no key is missed;
    /// if macOS refuses it the old one stays and the next health check asks
    /// again. Swallowed keys stay known, so their releases are still swallowed.
    func matchingTap(_ attached: AttachedEventTap, loop: CFRunLoop, generation: UInt64) -> AttachedEventTap {
        var attached = attached
        while let wanted = lock.withLock({ wantedInterest(generation: generation) }) {
            guard let tap = installTap(Self.eventMask(for: wanted), self) else {
                KeyFlowLog.input.error("The event tap could not be replaced; keeping the current one")
                return attached
            }
            let isCurrent = lock.withLock { () -> Bool in
                guard runGeneration == generation else { return false }
                eventTap = tap
                tapInterest = wanted
                keyboardTrigger.abortPendingRecognition()
                return true
            }
            guard isCurrent else {
                tap.invalidate()
                return attached
            }
            // Both taps deliver on this thread, so the old one is gone before
            // either can hand over an event: none is ever handled twice.
            attached.detach()
            attached = AttachedEventTap(tap, to: loop)
        }
        return attached
    }

    /// The interest the running tap lacks, or nil when it already matches or
    /// was stopped. Must be called with `lock` held.
    private func wantedInterest(generation: UInt64) -> EventInterest? {
        let wanted = EventInterest(snapshot: snapshot)
        return runGeneration == generation && wanted != tapInterest ? wanted : nil
    }
}
