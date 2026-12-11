import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Keyboard trigger engine")
struct KeyboardTriggerEngineTests {
    private func mapping(_ keyCode: UInt16, _ modifiers: ModifierKeys, consumes: Bool = true) -> Mapping {
        Mapping(
            name: "Rule \(keyCode)",
            isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: keyCode, modifiers: modifiers),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"),
            consumesKeyboardInput: consumes
        )
    }

    private func down(
        _ keyCode: UInt16, _ modifiers: ModifierKeys = [], repeat isRepeat: Bool = false, at time: Double = 0
    )
        -> KeyInputEvent
    {
        KeyInputEvent(phase: .down, keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat, timestamp: time)
    }

    private func up(_ keyCode: UInt16) -> KeyInputEvent {
        KeyInputEvent(phase: .up, keyCode: keyCode, timestamp: 0)
    }

    @Test("The index ignores unsupported modifier bits and keeps the first rule for a chord")
    func indexNormalizesAndPrefersFirst() {
        let first = mapping(40, [.command, .option])
        let second = mapping(40, [.command, .option])
        let index = KeyboardTriggerIndex(mappings: [first, second, mapping(41, [.control])])
        #expect(index.ruleIndex(keyCode: 40, modifiers: [.command, .option]) == 0)
        #expect(index.ruleIndex(keyCode: 40, modifiers: ModifierKeys(rawValue: 0b11 | 1 << 9)) == 0)
        #expect(index.ruleIndex(keyCode: 40, modifiers: [.command]) == nil)
        #expect(index.ruleIndex(keyCode: 41, modifiers: [.control]) == 2)
        #expect(index.count == 2)
    }

    @Test("The index agrees with a linear scan on seeded rule sets")
    func indexMatchesLinearScan() {
        var generator = SeededGenerator(seed: 0x5EED)
        let modifierChoices: [ModifierKeys] = [
            [.command], [.option], [.control], [.command, .shift], [.control, .option],
        ]
        let mappings = (0..<500).map { _ in
            mapping(
                UInt16.random(in: 0..<64, using: &generator), modifierChoices.randomElement(using: &generator) ?? [])
        }
        let index = KeyboardTriggerIndex(mappings: mappings)
        for keyCode in UInt16(0)..<64 {
            for modifiers in modifierChoices {
                let linear = mappings.firstIndex {
                    $0.trigger.keyCode == keyCode && $0.trigger.modifiers == modifiers
                }
                #expect(index.ruleIndex(keyCode: keyCode, modifiers: modifiers).map(Int.init) == linear)
            }
        }
    }

    @Test("A consumed chord swallows its repeats and release, and only fires once")
    func consumedChordLifecycle() {
        let rules = [mapping(40, [.command, .option])]
        let index = KeyboardTriggerIndex(mappings: rules)
        var engine = KeyboardTriggerEngine()
        #expect(
            engine.handle(down(40, [.command, .option]), index: index, mappings: rules, isPaused: false)
                == KeyInputDecision(disposition: .swallow, firedRuleIndex: 0))
        #expect(
            engine.handle(down(40, [.command, .option], repeat: true), index: index, mappings: rules, isPaused: false)
                == .swallow)
        #expect(engine.heldConsumedKeyCount == 1)
        #expect(engine.handle(up(40), index: index, mappings: rules, isPaused: false) == .swallow)
        #expect(engine.handle(up(40), index: index, mappings: rules, isPaused: false) == .passThrough)
        #expect(engine.heldConsumedKeyCount == 0)
    }

    @Test("A rule that does not consume input fires and passes the key through")
    func nonConsumingRule() {
        let rules = [mapping(40, [.command], consumes: false)]
        let index = KeyboardTriggerIndex(mappings: rules)
        var engine = KeyboardTriggerEngine()
        #expect(
            engine.handle(down(40, [.command]), index: index, mappings: rules, isPaused: false)
                == KeyInputDecision(disposition: .passThrough, firedRuleIndex: 0))
        #expect(engine.handle(up(40), index: index, mappings: rules, isPaused: false) == .passThrough)
    }

    @Test("Pausing stops matching but still swallows the release of an earlier swallowed key")
    func pausedKeepsLedger() {
        let rules = [mapping(40, [.command])]
        let index = KeyboardTriggerIndex(mappings: rules)
        var engine = KeyboardTriggerEngine()
        _ = engine.handle(down(40, [.command]), index: index, mappings: rules, isPaused: false)
        #expect(engine.handle(down(40, [.command]), index: index, mappings: rules, isPaused: true) == .passThrough)
        #expect(engine.handle(up(40), index: index, mappings: rules, isPaused: true) == .swallow)
    }

    @Test("Aborting recognition keeps the ledger; a full reset lets an orphan release through")
    func resetLevels() {
        let rules = [mapping(40, [.command])]
        let index = KeyboardTriggerIndex(mappings: rules)
        var engine = KeyboardTriggerEngine()
        _ = engine.handle(down(40, [.command]), index: index, mappings: rules, isPaused: false)
        engine.abortPendingRecognition()
        #expect(engine.heldConsumedKeyCount == 1)
        engine.resetTransientState()
        #expect(engine.handle(up(40), index: index, mappings: rules, isPaused: false) == .passThrough)
    }

    @Test("An unmatched press releases a stale consumed entry for the same key")
    func unmatchedPressClearsStaleEntry() {
        let rules = [mapping(40, [.command])]
        let index = KeyboardTriggerIndex(mappings: rules)
        var engine = KeyboardTriggerEngine()
        _ = engine.handle(down(40, [.command]), index: index, mappings: rules, isPaused: false)
        #expect(engine.handle(down(40), index: index, mappings: rules, isPaused: false) == .passThrough)
        #expect(engine.handle(up(40), index: index, mappings: rules, isPaused: false) == .passThrough)
    }

    @Test("The Escape counter is dormant until the emergency pause is enabled")
    func escapeCounterDormant() {
        var engine = KeyboardTriggerEngine()
        let index = KeyboardTriggerIndex(mappings: [])
        for press in 0..<5 {
            let decision = engine.handle(
                down(EmergencyPauseCounter.escapeKeyCode, at: Double(press) * 0.1),
                index: index,
                mappings: [],
                isPaused: false
            )
            #expect(decision == .passThrough)
        }
    }

    @Test("Five plain Escapes within two seconds signal once and still reach the app")
    func escapeCounterFires() {
        var engine = KeyboardTriggerEngine()
        engine.emergencyPauseEnabled = true
        let index = KeyboardTriggerIndex(mappings: [])
        let signals = (0..<6).map { press in
            engine.handle(
                down(EmergencyPauseCounter.escapeKeyCode, at: Double(press) * 0.3),
                index: index,
                mappings: [],
                isPaused: false
            )
        }
        #expect(signals.map(\.signal) == [.none, .none, .none, .none, .emergencyPause, .none])
        #expect(signals.allSatisfy { $0.disposition == .passThrough })
    }

    @Test("Slow, interrupted, repeated, or modified Escapes never signal")
    func escapeCounterRejects() {
        var slow = EmergencyPauseCounter()
        var slowResults: [Bool] = []
        for press in 0..<5 {
            slowResults.append(slow.record(keyCode: 53, modifiers: [], timestamp: Double(press) * 0.5025))
        }
        #expect(!slowResults.contains(true))
        var interrupted = EmergencyPauseCounter()
        for time in [0.0, 0.1, 0.2, 0.3] {
            _ = interrupted.record(keyCode: 53, modifiers: [], timestamp: time)
        }
        _ = interrupted.record(keyCode: 0, modifiers: [], timestamp: 0.35)
        let afterInterruption = interrupted.record(keyCode: 53, modifiers: [], timestamp: 0.4)
        #expect(!afterInterruption)
        var shifted = EmergencyPauseCounter()
        var shiftedResults: [Bool] = []
        for press in 0..<5 {
            shiftedResults.append(shifted.record(keyCode: 53, modifiers: [.shift], timestamp: Double(press) * 0.1))
        }
        #expect(!shiftedResults.contains(true))

        var engine = KeyboardTriggerEngine()
        engine.emergencyPauseEnabled = true
        let index = KeyboardTriggerIndex(mappings: [])
        _ = engine.handle(down(53, at: 0), index: index, mappings: [], isPaused: false)
        let repeats = (1..<6).map {
            engine.handle(down(53, repeat: true, at: Double($0) * 0.1), index: index, mappings: [], isPaused: false)
        }
        #expect(repeats.allSatisfy { $0.signal == .none })
    }

    @Test("The counter fires again only after five fresh presses")
    func escapeCounterResetsAfterFiring() {
        var counter = EmergencyPauseCounter()
        var first: [Bool] = []
        var second: [Bool] = []
        for press in 0..<5 { first.append(counter.record(keyCode: 53, modifiers: [], timestamp: Double(press) * 0.1)) }
        for press in 5..<10 {
            second.append(counter.record(keyCode: 53, modifiers: [], timestamp: Double(press) * 0.1))
        }
        #expect(first == [false, false, false, false, true])
        #expect(second == [false, false, false, false, true])
    }
}

/// A deterministic generator so seeded rule sets are the same on every run.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
