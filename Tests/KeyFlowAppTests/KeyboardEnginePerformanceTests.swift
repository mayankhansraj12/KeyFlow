import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Keyboard event tap performance", .serialized)
struct KeyboardEnginePerformanceTests {
    @Test("The tap handler decides real key events within about twenty microseconds each in a debug build")
    func performanceBudgetKeyboardTapHandler() throws {
        let engine = KeyboardEngine(
            syntheticMarker: 9_800,
            onMatch: { _ in },
            onStatus: { _ in },
            onGestureClick: { _, _ in false },
            modifierTapVeto: ModifierTapVeto(isSecureInputOn: { true }, secondsSinceLast: { _ in 0 }),
            installTap: { _, _ in nil }
        )
        let mappings = (0..<100).map { position in
            Mapping(
                name: "Rule \(position)",
                isEnabled: true,
                trigger: .init(kind: .keyboard, keyCode: UInt16(position), modifiers: [.command, .option]),
                action: .init(kind: .launchApplication, value: "com.apple.Safari"),
                consumesKeyboardInput: false
            )
        }
        let tap = Mapping(
            name: "Tap", isEnabled: true, trigger: .modifierTap(.rightCommand),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"))
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(mappings: mappings + [tap])))
        var events: [(CGEventType, CGEvent)] = []
        for position in 0..<10_000 {
            // One event in ten is ⌘ going down or up, as while a modifier-tap
            // shortcut is on.
            if position.isMultiple(of: 10) {
                let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 54, keyDown: true))
                event.type = .flagsChanged
                event.flags = CGEventFlags(rawValue: position.isMultiple(of: 20) ? 0x10_0010 : 0)
                events.append((.flagsChanged, event))
                continue
            }
            let isDown = position.isMultiple(of: 2)
            let event = try #require(
                CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(position % 120 + 1), keyDown: isDown)
            )
            event.flags = position.isMultiple(of: 3) ? [.maskCommand, .maskAlternate] : []
            events.append((isDown ? .keyDown : .keyUp, event))
        }
        var passed = 0
        let fastest = fastestWallClockRun(runs: 5) {
            for (type, event) in events where engine.handle(type: type, event: event) != nil {
                passed += 1
            }
        }
        #expect(passed > 0)
        #expect(fastest < wallClockBudget(.milliseconds(200)))
    }
}
