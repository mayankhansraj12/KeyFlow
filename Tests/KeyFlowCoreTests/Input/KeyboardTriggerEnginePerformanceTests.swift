import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Keyboard trigger engine performance", .serialized)
struct KeyboardTriggerEnginePerformanceTests {
    @Test("Mixed keyboard events stay within about two microseconds each in the Core engine")
    func performanceBudgetKeyboardTriggerEngine() {
        let modifierChoices: [ModifierKeys] = [[.command], [.option], [.control, .option], [.command, .shift]]
        var generator = SeededGenerator(seed: 0xBEEF)
        let mappings = (0..<200).map { position in
            Mapping(
                name: "Rule \(position)",
                isEnabled: true,
                trigger: .init(
                    kind: .keyboard,
                    keyCode: UInt16(position % 100),
                    modifiers: modifierChoices[position % modifierChoices.count]
                ),
                action: .init(kind: .launchApplication, value: "com.apple.Safari")
            )
        }
        let index = KeyboardTriggerIndex(mappings: mappings)
        let events = (0..<100_000).map { position -> KeyInputEvent in
            let keyCode = UInt16.random(in: 0..<128, using: &generator)
            let modifiers = modifierChoices.randomElement(using: &generator) ?? []
            return KeyInputEvent(
                phase: position.isMultiple(of: 2) ? .down : .up,
                keyCode: keyCode,
                modifiers: modifiers,
                isRepeat: position.isMultiple(of: 7),
                timestamp: Double(position) * 0.001
            )
        }
        var swallowed = 0
        let fastest = fastestWallClockRun(runs: 5) {
            var engine = KeyboardTriggerEngine()
            engine.emergencyPauseEnabled = true
            for event in events
            where engine.handle(event, index: index, mappings: mappings, isPaused: false).disposition == .swallow {
                swallowed += 1
            }
        }
        #expect(swallowed > 0)
        #expect(fastest < wallClockBudget(.milliseconds(200)))
    }
}
