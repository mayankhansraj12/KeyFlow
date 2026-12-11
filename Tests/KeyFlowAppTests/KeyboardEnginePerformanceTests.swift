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
            onGestureClick: { _, _ in false }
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
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(mappings: mappings)))
        var events: [(CGEventType, CGEvent)] = []
        for position in 0..<10_000 {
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
