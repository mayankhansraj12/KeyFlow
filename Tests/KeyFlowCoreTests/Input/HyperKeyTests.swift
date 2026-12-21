import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Hyper Key")
struct HyperKeyTests {
    private let f18 = HyperKeySettings.keyCode

    private func engine(tapSendsEscape: Bool = true) -> KeyboardTriggerEngine {
        var engine = KeyboardTriggerEngine()
        engine.hyperKey = HyperKeySettings(isEnabled: true, tapSendsEscape: tapSendsEscape)
        return engine
    }

    private func event(_ phase: KeyInputEvent.Phase, _ keyCode: UInt16, at time: Double, repeat isRepeat: Bool = false)
        -> KeyInputEvent
    {
        KeyInputEvent(phase: phase, keyCode: keyCode, isRepeat: isRepeat, timestamp: time)
    }

    private let hyperRule = Mapping(
        name: "Hyper K", isEnabled: true,
        trigger: .init(kind: .keyboard, keyCode: 40, modifiers: [.hyper]),
        action: .init(kind: .launchApplication, value: "com.apple.Safari"))

    @Test("A quick tap on its own sends Escape; a long press or a disabled tap doesn't")
    func taps() {
        let index = KeyboardTriggerIndex(mappings: [])
        var quick = engine()
        #expect(quick.handle(event(.down, f18, at: 1), index: index, mappings: [], isPaused: false) == .swallow)
        #expect(
            quick.handle(event(.up, f18, at: 1.25), index: index, mappings: [], isPaused: false).signal == .hyperTap)
        var slow = engine()
        _ = slow.handle(event(.down, f18, at: 1), index: index, mappings: [], isPaused: false)
        _ = slow.handle(event(.down, f18, at: 1.1, repeat: true), index: index, mappings: [], isPaused: false)
        #expect(slow.handle(event(.up, f18, at: 1.251), index: index, mappings: [], isPaused: false) == .swallow)
        var silent = engine(tapSendsEscape: false)
        _ = silent.handle(event(.down, f18, at: 1), index: index, mappings: [], isPaused: false)
        #expect(silent.handle(event(.up, f18, at: 1.1), index: index, mappings: [], isPaused: false).signal == .none)
    }

    @Test("Hyper chords fire and swallow; unassigned ones are swallowed with a signal")
    func chords() {
        let index = KeyboardTriggerIndex(mappings: [hyperRule])
        var hyper = engine()
        _ = hyper.handle(event(.down, f18, at: 1), index: index, mappings: [hyperRule], isPaused: false)
        #expect(hyper.isHyperHeld)
        #expect(
            hyper.handle(event(.down, 40, at: 1.1), index: index, mappings: [hyperRule], isPaused: false)
                == KeyInputDecision(disposition: .swallow, firedRuleIndex: 0))
        #expect(
            hyper.handle(event(.down, 40, at: 1.2, repeat: true), index: index, mappings: [hyperRule], isPaused: false)
                == .swallow)
        #expect(
            hyper.handle(event(.down, 38, at: 1.3), index: index, mappings: [hyperRule], isPaused: false)
                == KeyInputDecision(disposition: .swallow, signal: .unmatchedHyperKey))
        #expect(
            hyper.handle(event(.up, f18, at: 1.4), index: index, mappings: [hyperRule], isPaused: false).signal == .none
        )
        #expect(hyper.handle(event(.up, 40, at: 1.5), index: index, mappings: [hyperRule], isPaused: false) == .swallow)
        #expect(hyper.handle(event(.up, 38, at: 1.5), index: index, mappings: [hyperRule], isPaused: false) == .swallow)
        #expect(
            hyper.handle(event(.down, 40, at: 2), index: index, mappings: [hyperRule], isPaused: false) == .passThrough)
    }

    @Test("Off, paused, released, or reset, F18 and keys pass normally")
    func passThrough() {
        let index = KeyboardTriggerIndex(mappings: [hyperRule])
        var off = KeyboardTriggerEngine()
        #expect(
            off.handle(event(.down, f18, at: 1), index: index, mappings: [hyperRule], isPaused: false) == .passThrough)
        var paused = engine()
        #expect(
            paused.handle(event(.down, f18, at: 1), index: index, mappings: [hyperRule], isPaused: true) == .passThrough
        )
        #expect(
            paused.handle(event(.up, f18, at: 1.1), index: index, mappings: [hyperRule], isPaused: true) == .passThrough
        )
        var released = engine()
        _ = released.handle(event(.down, f18, at: 1), index: index, mappings: [hyperRule], isPaused: false)
        released.releaseHyper()
        #expect(
            released.handle(event(.down, 38, at: 1.1), index: index, mappings: [hyperRule], isPaused: false)
                == .passThrough)
        var reset = engine()
        _ = reset.handle(event(.down, f18, at: 1), index: index, mappings: [hyperRule], isPaused: false)
        reset.resetTransientState()
        #expect(!reset.isHyperHeld)
        reset.hyperKey = .default
        #expect(!reset.isHyperHeld)
    }

    @Test("✦ counts as a shortcut modifier, shows as ✦, and old files lose the stray bit")
    func modelAndMigration() throws {
        #expect(KeyboardShortcutRules.isAllowed(keyCode: 40, modifiers: [.hyper]))
        #expect(ModifierKeys([.hyper, .shift]).displayName == "✦⇧")
        #expect(KeyStroke(keyCode: 40, modifiers: [.hyper]).displayName == "✦K")
        let data = Data(
            """
            {"schemaVersion":27,"revision":1,"mappings":[{"id":"7B0C2F4E-1D3A-4F5B-9C8D-0E1F2A3B4C5D",
            "name":"Old","isEnabled":true,"trigger":{"kind":"keyboard","keyCode":40,"modifiers":35},
            "action":{"kind":"launchApplication","value":"com.apple.Safari"},"consumesKeyboardInput":true,
            "createdAt":0,"updatedAt":0}]}
            """.utf8)
        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())
        #expect(migrated.mappings.first?.trigger.modifiers == [.command, .option])
        #expect(migrated.applicationPreferences.hyperKey == .default)
        let decoded = try JSONDecoder().decode(HyperKeySettings.self, from: Data("{}".utf8))
        #expect(!decoded.isEnabled && decoded.tapSendsEscape)
    }
}
