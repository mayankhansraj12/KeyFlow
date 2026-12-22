/// The keyboard half of the event tap as a pure state machine: it matches chords
/// against a snapshot's rules and remembers which keys it swallowed so their
/// repeats and releases are swallowed too.
///
/// The tap calls `handle` under its lock for every non-synthetic key event and
/// applies the decision. Nothing here allocates per event after the first
/// press of a consumed key, reads the clock, or performs I/O.
public struct KeyboardTriggerEngine: Sendable {
    /// The chord of the repeat-while-held rule that fired last.
    private struct HeldRepeat: Sendable {
        let keyCode: UInt16
        let modifiers: ModifierKeys
        let ruleIndex: Int32
    }

    private var consumedKeyCodes: Set<UInt16> = []
    private var escapeCounter = EmergencyPauseCounter()
    /// Off until the emergency pause setting exists; the counter stays dormant.
    public var emergencyPauseEnabled = false
    /// Hyper Key: F18 (Caps Lock remapped) acts as the ✦ modifier.
    public var hyperKey = HyperKeySettings.default {
        didSet { if !hyperKey.isEnabled { hyper.reset() } }
    }
    private var hyper = HyperKeyState()
    private var modifierTap = ModifierTapDetector()
    private var heldRepeat: HeldRepeat?

    public var isHyperHeld: Bool { hyper.isHeld }

    /// For the event tap's physical key check: Hyper isn't really held.
    public mutating func releaseHyper() {
        hyper.reset()
    }

    public init() {
        consumedKeyCodes.reserveCapacity(8)
    }

    public var heldConsumedKeyCount: Int { consumedKeyCodes.count }

    /// `isPaused` events never fire rules, but a release of a key swallowed
    /// before the pause is still swallowed so the app never sees half a chord.
    public mutating func handle(
        _ event: KeyInputEvent,
        index: KeyboardTriggerIndex,
        mappings: [Mapping],
        isPaused: Bool,
        application: Int32 = ApplicationContextTable.unknown
    ) -> KeyInputDecision {
        // Any key at all means a held modifier is being used as a modifier.
        modifierTap.reset()
        if hyperKey.isEnabled, event.keyCode == HyperKeySettings.keyCode {
            return handleHyperKey(event, isPaused: isPaused)
        }
        switch event.phase {
        case .up:
            if heldRepeat?.keyCode == event.keyCode { heldRepeat = nil }
            return consumedKeyCodes.remove(event.keyCode) == nil ? .passThrough : .swallow
        case .down:
            guard !isPaused else { return .passThrough }
            if hyper.isHeld {
                return handleWithHyper(event, index: index, mappings: mappings, application: application)
            }
            if event.isRepeat {
                // A repeat never fires a rule again; a consumed chord stays
                // swallowed for as long as its key is held.
                return consumedKeyCodes.contains(event.keyCode)
                    ? repeatDecision(keyCode: event.keyCode, modifiers: event.modifiers) : .passThrough
            }
            var signal = KeyInputDecision.Signal.none
            if emergencyPauseEnabled,
                escapeCounter.record(keyCode: event.keyCode, modifiers: event.modifiers, timestamp: event.timestamp)
            {
                signal = .emergencyPause
            }
            guard
                let position = index.ruleIndex(
                    keyCode: event.keyCode, modifiers: event.modifiers, application: application),
                mappings.indices.contains(Int(position))
            else {
                consumedKeyCodes.remove(event.keyCode)
                return KeyInputDecision(disposition: .passThrough, signal: signal)
            }
            noteFired(position, mappings: mappings, keyCode: event.keyCode, modifiers: event.modifiers)
            guard mappings[Int(position)].consumesKeyboardInput else {
                consumedKeyCodes.remove(event.keyCode)
                return KeyInputDecision(disposition: .passThrough, firedRuleIndex: position, signal: signal)
            }
            consumedKeyCodes.insert(event.keyCode)
            return KeyInputDecision(disposition: .swallow, firedRuleIndex: position, signal: signal)
        }
    }

    /// Feeds one modifier change and returns the modifier-tap rule it completes.
    /// Modifier keys are never swallowed, so there is nothing else to decide.
    /// Keys without a rule here, fn and Caps Lock included, end any tap.
    public mutating func handleModifier(
        _ event: ModifierInputEvent,
        index: KeyboardTriggerIndex,
        mappings: [Mapping],
        isPaused: Bool,
        application: Int32 = ApplicationContextTable.unknown
    ) -> ModifierTapMatch? {
        // A held ✦ is a modifier too, so nothing pressed with it is a tap.
        guard !isPaused, !hyper.isHeld,
            let position = index.tapRuleIndex(keyCode: event.keyCode, application: application),
            mappings.indices.contains(Int(position))
        else {
            modifierTap.reset()
            return nil
        }
        guard let startedAt = modifierTap.handle(event, requiredTaps: mappings[Int(position)].trigger.tapCount)
        else { return nil }
        heldRepeat = nil
        return ModifierTapMatch(ruleIndex: position, startedAt: startedAt)
    }

    /// Remembers a repeat-while-held rule that fires; any other rule ends it.
    private mutating func noteFired(_ position: Int32, mappings: [Mapping], keyCode: UInt16, modifiers: ModifierKeys) {
        heldRepeat =
            mappings[Int(position)].repeatsWhileHeld == true
            ? HeldRepeat(
                keyCode: keyCode, modifiers: modifiers.intersection(.supportedMask), ruleIndex: position)
            : nil
    }

    /// A swallowed key's autorepeat: presses the held rule's keys again only
    /// while exactly its chord is down.
    private func repeatDecision(keyCode: UInt16, modifiers: ModifierKeys) -> KeyInputDecision {
        guard let heldRepeat, heldRepeat.keyCode == keyCode,
            heldRepeat.modifiers == modifiers.intersection(.supportedMask)
        else { return .swallow }
        return KeyInputDecision(disposition: .swallow, repeatedRuleIndex: heldRepeat.ruleIndex)
    }

    /// For clicks and trackpad gestures: ends a modifier tap in progress.
    public mutating func interruptModifierTap() {
        modifierTap.reset()
    }

    /// F18 is Hyper itself: never passed to apps while Hyper Key is on.
    private mutating func handleHyperKey(_ event: KeyInputEvent, isPaused: Bool) -> KeyInputDecision {
        switch event.phase {
        case .down:
            guard !isPaused else { return .passThrough }
            hyper.press(at: event.timestamp, isRepeat: event.isRepeat)
            return .swallow
        case .up:
            let wasHeld = hyper.isHeld
            let tapped = hyper.release(at: event.timestamp)
            guard wasHeld else { return isPaused ? .passThrough : .swallow }
            return KeyInputDecision(
                disposition: .swallow, signal: tapped && hyperKey.tapSendsEscape ? .hyperTap : .none)
        }
    }

    /// A key pressed while Hyper is held matches with ✦ and is always
    /// swallowed, so Caps Lock combinations never type into the app.
    private mutating func handleWithHyper(
        _ event: KeyInputEvent,
        index: KeyboardTriggerIndex,
        mappings: [Mapping],
        application: Int32
    ) -> KeyInputDecision {
        hyper.interrupt()
        var modifiers = event.modifiers
        modifiers.insert(.hyper)
        if event.isRepeat {
            return repeatDecision(keyCode: event.keyCode, modifiers: modifiers)
        }
        consumedKeyCodes.insert(event.keyCode)
        guard
            let position = index.ruleIndex(keyCode: event.keyCode, modifiers: modifiers, application: application),
            mappings.indices.contains(Int(position))
        else { return KeyInputDecision(disposition: .swallow, signal: .unmatchedHyperKey) }
        noteFired(position, mappings: mappings, keyCode: event.keyCode, modifiers: modifiers)
        return KeyInputDecision(disposition: .swallow, firedRuleIndex: position)
    }

    /// For a switch to any other app: what was begun in one app never finishes
    /// in the next.
    public mutating func endGesturesForApplicationSwitch() {
        modifierTap.reset()
        heldRepeat = nil
    }

    /// For a snapshot swap or an app switch: forgets partial recognition but
    /// keeps the swallowed-key ledger, so the release of a swallowed key is
    /// still swallowed.
    public mutating func abortPendingRecognition() {
        escapeCounter.reset()
        modifierTap.reset()
        heldRepeat = nil
    }

    /// For a disabled tap, pause, Secure Input, sleep, or stop: forgets
    /// everything. Afterwards nothing is swallowed until a new press matches,
    /// and a release whose press was swallowed earlier reaches the app.
    public mutating func resetTransientState() {
        consumedKeyCodes.removeAll(keepingCapacity: true)
        escapeCounter.reset()
        hyper.reset()
        modifierTap.reset()
        heldRepeat = nil
    }
}
