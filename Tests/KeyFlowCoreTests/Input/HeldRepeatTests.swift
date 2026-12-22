import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Repeat while held")
struct HeldRepeatTests {
    private static let chord: ModifierKeys = [.control, .option]
    private let repeating = KeyInputDecision(disposition: .swallow, repeatedRuleIndex: 0)

    private func pressKeys(_ keyCode: UInt16, _ modifiers: ModifierKeys = chord, repeats: Bool? = true) -> Mapping {
        Mapping(
            name: "Press \(keyCode)", isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: keyCode, modifiers: modifiers),
            action: .init(kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 125, modifiers: [])),
            repeatsWhileHeld: repeats)
    }

    /// Rule 0 repeats, rule 1 doesn't, rule 2 repeats with ✦, rule 3 is a tap.
    private var rules: [Mapping] {
        [
            pressKeys(38), pressKeys(40, repeats: nil), pressKeys(38, [.hyper]),
            Mapping(
                name: "Tap", isEnabled: true, trigger: .modifierTap(.rightCommand),
                action: .init(kind: .launchApplication, value: "com.apple.Safari")),
        ]
    }

    private func send(
        _ engine: inout KeyboardTriggerEngine, _ phase: KeyInputEvent.Phase = .down, _ keyCode: UInt16 = 38,
        _ modifiers: ModifierKeys = chord, repeat isRepeat: Bool = false, isPaused: Bool = false
    ) -> KeyInputDecision {
        engine.handle(
            KeyInputEvent(phase: phase, keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat, timestamp: 1),
            index: KeyboardTriggerIndex(mappings: rules), mappings: rules, isPaused: isPaused)
    }

    /// An engine whose repeating rule has fired and whose keys are still down.
    private func held() -> KeyboardTriggerEngine {
        var engine = KeyboardTriggerEngine()
        #expect(send(&engine) == KeyInputDecision(disposition: .swallow, firedRuleIndex: 0))
        return engine
    }

    @Test("The first press fires; each autorepeat asks only for the keys again, until release")
    func lifecycle() {
        var engine = held()
        for _ in 0..<3 { #expect(send(&engine, repeat: true) == repeating) }
        #expect(send(&engine, .up) == .swallow)
        #expect(send(&engine, repeat: true) == .passThrough)
        #expect(send(&engine) == KeyInputDecision(disposition: .swallow, firedRuleIndex: 0))
    }

    @Test("With other modifiers the key is only swallowed, and unsupported flags don't matter")
    func changedModifiers() {
        var engine = held()
        #expect(send(&engine, .down, 38, [.control], repeat: true) == .swallow)
        #expect(send(&engine, .down, 38, [.control, .option, .shift], repeat: true) == .swallow)
        #expect(send(&engine, .down, 38, [], repeat: true) == .swallow)
        let extraBit = Self.chord.union(ModifierKeys(rawValue: 1 << 9))
        #expect(send(&engine, .down, 38, extraBit, repeat: true) == repeating)
    }

    @Test("Rules without the choice stay silent while held, and firing one ends another's repeat")
    func otherRules() {
        var plain = KeyboardTriggerEngine()
        #expect(send(&plain, .down, 40) == KeyInputDecision(disposition: .swallow, firedRuleIndex: 1))
        #expect(send(&plain, .down, 40, repeat: true) == .swallow)
        var replaced = held()
        #expect(send(&replaced, .down, 40).firedRuleIndex == 1)
        #expect(send(&replaced, repeat: true) == .swallow)
        var tapped = held()
        let index = KeyboardTriggerIndex(mappings: rules)
        for isDown in [true, false] {
            _ = tapped.handleModifier(
                ModifierInputEvent(keyCode: 54, isDown: isDown, timestamp: 1), index: index, mappings: rules,
                isPaused: false)
        }
        #expect(send(&tapped, repeat: true) == .swallow)
        var otherKeyReleased = held()
        #expect(send(&otherKeyReleased, .up, 40) == .passThrough)
        #expect(send(&otherKeyReleased, repeat: true) == repeating)
    }

    @Test("✦ shortcuts repeat while ✦ is held, and only swallow once it is released")
    func hyper() {
        let f18 = HyperKeySettings.keyCode
        var engine = KeyboardTriggerEngine()
        engine.hyperKey = HyperKeySettings(isEnabled: true)
        #expect(send(&engine, .down, f18, []) == .swallow)
        #expect(send(&engine, .down, 38, []).firedRuleIndex == 2)
        let expected = KeyInputDecision(disposition: .swallow, repeatedRuleIndex: 2)
        #expect(send(&engine, .down, 38, [], repeat: true) == expected)
        #expect(send(&engine, .down, 38, [.shift], repeat: true) == .swallow)
        #expect(send(&engine, .up, f18, []) == .swallow)
        #expect(send(&engine, .down, 38, [], repeat: true) == .swallow)
    }

    @Test("Aborting, switching apps, resetting, or pausing ends the repeat; only a reset frees the key")
    func ending() {
        var aborted = held()
        aborted.abortPendingRecognition()
        #expect(send(&aborted, repeat: true) == .swallow)
        var switched = held()
        switched.endGesturesForApplicationSwitch()
        #expect(send(&switched, repeat: true) == .swallow)
        var reset = held()
        reset.resetTransientState()
        #expect(send(&reset, repeat: true) == .passThrough)
        var paused = held()
        #expect(send(&paused, repeat: true, isPaused: true) == .passThrough)
    }
}
