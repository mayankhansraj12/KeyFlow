import Foundation
import Testing

@testable import KeyFlowCore

/// Drives an engine with scripted modifier and key events.
private struct TapScript {
    let snapshot: RuntimeSnapshot
    var engine = KeyboardTriggerEngine()
    var isPaused = false
    var application: String?

    init(_ mappings: [Mapping], hyperKey: Bool = false) {
        var preferences = ApplicationPreferences.default
        preferences.hyperKey = HyperKeySettings(isEnabled: hyperKey)
        snapshot = RuntimeSnapshot(
            configuration: KeyFlowConfiguration(mappings: mappings, applicationPreferences: preferences))
        engine.hyperKey = snapshot.hyperKey
    }

    /// Returns the name of the rule this change completes.
    mutating func modifier(_ keyCode: UInt16, down: Bool, others: Bool = false, at time: Double) -> String? {
        match(keyCode, down: down, others: others, at: time).map { snapshot.keyboardMappings[Int($0.ruleIndex)].name }
    }

    mutating func match(_ keyCode: UInt16, down: Bool, others: Bool = false, at time: Double) -> ModifierTapMatch? {
        engine.handleModifier(
            ModifierInputEvent(keyCode: keyCode, isDown: down, otherModifierHeld: others, timestamp: time),
            index: snapshot.keyboardIndex, mappings: snapshot.keyboardMappings, isPaused: isPaused,
            application: snapshot.applications.index(of: application))
    }

    mutating func tap(_ key: ModifierTapKey, at time: Double, hold: Double = 0.1) -> String? {
        let pressed = modifier(key.keyCode, down: true, at: time)
        return pressed ?? modifier(key.keyCode, down: false, at: time + hold)
    }

    @discardableResult
    mutating func key(_ phase: KeyInputEvent.Phase, _ keyCode: UInt16, repeat isRepeat: Bool = false, at time: Double)
        -> KeyInputDecision
    {
        engine.handle(
            KeyInputEvent(phase: phase, keyCode: keyCode, isRepeat: isRepeat, timestamp: time),
            index: snapshot.keyboardIndex, mappings: snapshot.keyboardMappings, isPaused: isPaused)
    }
}

@Suite("Modifier-tap recognition")
struct ModifierTapEngineTests {
    private func rule(
        _ name: String, _ key: ModifierTapKey = .rightCommand, count: Int = 1, condition: ApplicationCondition? = nil,
        isEnabled: Bool = true
    ) -> Mapping {
        Mapping(
            name: name, isEnabled: isEnabled, trigger: .modifierTap(key, count: count),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"), applicationCondition: condition)
    }

    @Test("A tap fires on release up to 250 ms after the press, and reports when it began")
    func singleTapTiming() {
        var script = TapScript([rule("Tap")])
        #expect(script.match(54, down: true, at: 10) == nil)
        #expect(script.match(54, down: false, at: 10.25) == ModifierTapMatch(ruleIndex: 0, startedAt: 10))
        #expect(script.tap(.rightCommand, at: 20, hold: 0.251) == nil)
        #expect(script.tap(.rightCommand, at: 21, hold: 0.25) == "Tap")
        #expect(script.modifier(54, down: false, at: 21.3) == nil)
        #expect(script.tap(.rightCommand, at: 30, hold: -0.1) == nil)
    }

    @Test("A double tap needs its second press within 300 ms of the first release")
    func doubleTapTiming() {
        var script = TapScript([rule("Double", count: 2)])
        #expect(script.tap(.rightCommand, at: 1) == nil)
        _ = script.match(54, down: true, at: 1.4)
        #expect(script.match(54, down: false, at: 1.65) == ModifierTapMatch(ruleIndex: 0, startedAt: 1))
        #expect(script.tap(.rightCommand, at: 5) == nil)
        #expect(script.tap(.rightCommand, at: 5.401) == nil)
        #expect(script.tap(.rightCommand, at: 5.7) == "Double")
        #expect(script.tap(.rightCommand, at: 8) == nil)
        #expect(script.tap(.rightCommand, at: 8.2, hold: 0.251) == nil)
        #expect(script.tap(.rightCommand, at: 8.6) == nil)
    }

    @Test("A third tap starts over instead of firing the double tap again")
    func tripleTap() {
        var script = TapScript([rule("Double", count: 2)])
        let fired = (0..<4).map { script.tap(.rightCommand, at: Double($0) * 0.2) }
        #expect(fired == [nil, "Double", nil, "Double"])
    }

    @Test("The left and right key are different, even when tapped one after the other")
    func sides() {
        var single = TapScript([rule("Right")])
        #expect(single.tap(.leftCommand, at: 1) == nil)
        #expect(single.tap(.rightCommand, at: 2) == "Right")
        var double = TapScript([rule("Right", count: 2), rule("Left", .leftCommand, count: 2)])
        #expect(double.tap(.rightCommand, at: 1) == nil)
        #expect(double.tap(.leftCommand, at: 1.2) == nil)
        #expect(double.tap(.rightCommand, at: 1.4) == nil)
        #expect(double.tap(.rightCommand, at: 1.6) == "Right")
    }

    @Test("A modifier pressed with another one, or joined by one, is not a tap")
    func otherModifiers() {
        var script = TapScript([rule("Tap"), rule("Shift", .leftShift)])
        #expect(script.modifier(54, down: true, others: true, at: 1) == nil)
        #expect(script.modifier(54, down: false, at: 1.1) == nil)
        _ = script.modifier(54, down: true, at: 2)
        #expect(script.modifier(54, down: false, others: true, at: 2.1) == nil)
        _ = script.modifier(54, down: true, at: 3)
        _ = script.modifier(56, down: true, others: true, at: 3.05)
        #expect(script.modifier(56, down: false, others: true, at: 3.1) == nil)
        #expect(script.modifier(54, down: false, at: 3.15) == nil)
    }

    @Test("Any other input during a tap, or between two taps, cancels it", arguments: 0..<7)
    func interruptions(source: Int) {
        func interrupt(_ script: inout TapScript, at time: Double) {
            switch source {
            case 0: script.key(.down, 0, at: time)
            case 1: script.key(.up, 0, at: time)
            case 2: script.key(.down, 0, repeat: true, at: time)
            case 3: script.engine.interruptModifierTap()
            case 4: _ = script.modifier(57, down: false, at: time)
            case 5: _ = script.modifier(63, down: false, at: time)
            default: script.key(.down, HyperKeySettings.keyCode, at: time)
            }
        }
        var single = TapScript([rule("Tap")], hyperKey: true)
        _ = single.modifier(54, down: true, at: 1)
        interrupt(&single, at: 1.05)
        #expect(single.modifier(54, down: false, at: 1.1) == nil)
        var double = TapScript([rule("Double", count: 2)], hyperKey: true)
        #expect(double.tap(.rightCommand, at: 1) == nil)
        interrupt(&double, at: 1.15)
        double.key(.up, HyperKeySettings.keyCode, at: 1.16)
        #expect(double.tap(.rightCommand, at: 1.2) == nil)
        #expect(double.tap(.rightCommand, at: 1.4) == "Double")
    }

    @Test("A modifier tapped while ✦ is held is part of a ✦ shortcut, not a tap")
    func hyperHeld() {
        var script = TapScript([rule("Tap")], hyperKey: true)
        script.key(.down, HyperKeySettings.keyCode, at: 1)
        #expect(script.tap(.rightCommand, at: 1.1) == nil)
        script.key(.up, HyperKeySettings.keyCode, at: 1.3)
        #expect(script.tap(.rightCommand, at: 1.4) == "Tap")
    }

    @Test("Pausing, resetting, and aborting each forget a tap in progress")
    func pauseResetAbort() {
        var paused = TapScript([rule("Tap")])
        _ = paused.modifier(54, down: true, at: 1)
        paused.isPaused = true
        #expect(paused.modifier(54, down: false, at: 1.1) == nil)
        #expect(paused.tap(.rightCommand, at: 1.2) == nil)
        _ = paused.modifier(54, down: true, at: 2)
        paused.isPaused = false
        #expect(paused.modifier(54, down: false, at: 2.1) == nil)
        for forget in [{ $0.resetTransientState() }, { $0.abortPendingRecognition() }]
            as [(inout KeyboardTriggerEngine) -> Void]
        {
            var script = TapScript([rule("Double", count: 2)])
            #expect(script.tap(.rightCommand, at: 1) == nil)
            forget(&script.engine)
            #expect(script.tap(.rightCommand, at: 1.2) == nil)
            #expect(script.tap(.rightCommand, at: 1.4) == "Double")
        }
    }

    @Test("The app in front picks the rule, and that rule decides how many taps are needed")
    func applicationPrecedence() {
        let safari = ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.apple.Safari"])
        let notMail = ApplicationCondition(mode: .exceptIn, bundleIdentifiers: ["com.apple.mail"])
        var script = TapScript([
            rule("Elsewhere", condition: notMail), rule("Safari", count: 2, condition: safari),
        ])
        #expect(script.snapshot.keyboardMappings.count == 2)
        #expect(script.tap(.rightCommand, at: 1) == "Elsewhere")
        script.application = "com.apple.Safari"
        #expect(script.tap(.rightCommand, at: 2) == nil)
        #expect(script.tap(.rightCommand, at: 2.2) == "Safari")
        script.application = "com.apple.mail"
        #expect(script.tap(.rightCommand, at: 3) == nil)
    }

    @Test("A snapshot asks for modifier events only for a usable modifier-tap rule")
    func snapshotNeed() {
        func needs(_ mappings: [Mapping]) -> Bool {
            RuntimeSnapshot(configuration: KeyFlowConfiguration(mappings: mappings)).needsModifierEvents
        }
        let chord = Mapping(
            name: "Chord", isEnabled: true,
            action: .init(kind: .launchApplication, value: "com.apple.Safari"))
        #expect(!needs([]))
        #expect(!needs([chord]))
        #expect(needs([chord, rule("Tap")]))
        #expect(!needs([rule("Off", isEnabled: false)]))
        #expect(!needs([rule("Invalid", count: 3)]))
        #expect(!needs([rule("Single"), rule("Double", count: 2)]))
    }

    @Test("Taps and chords on one key code never match each other or reach the Trigger Inspector")
    func separateFromChords() {
        let chordOnSameCode = Mapping(
            name: "Chord", isEnabled: true, trigger: .init(kind: .keyboard, keyCode: 54, modifiers: [.command]),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"))
        let mappings = [rule("Tap"), chordOnSameCode]
        let index = KeyboardTriggerIndex(mappings: mappings)
        #expect(index.count == 2)
        #expect(index.tapRuleIndex(keyCode: 54) == 0)
        #expect(index.tapRuleIndex(keyCode: 55) == nil)
        #expect(index.ruleIndex(keyCode: 54, modifiers: []) == nil)
        #expect(index.ruleIndex(keyCode: 54, modifiers: [.command]) == 1)
        let configuration = KeyFlowConfiguration(mappings: mappings)
        #expect(
            TriggerExplainer.explain(keyCode: 54, modifiers: [], configuration: configuration, state: .init())
                == [.noRule])
        #expect(
            TriggerExplainer.explain(keyCode: 54, modifiers: [.command], configuration: configuration, state: .init())
                == [.wouldRun("Chord")])
    }
}
