import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

private final class PressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var matched: [String] = []
    private var repeated: [KeyStroke] = []
    var matches: [String] { lock.withLock { matched } }
    var repeats: [KeyStroke] { lock.withLock { repeated } }
    func match(_ name: String) { lock.withLock { matched.append(name) } }
    func press(_ keyStroke: KeyStroke) { lock.withLock { repeated.append(keyStroke) } }
}

@Suite("Repeat while held through the event tap")
struct HeldRepeatEventTests {
    private let log = PressLog()
    private let pageDown = KeyStroke(keyCode: 121, modifiers: [.shift])

    private func engine(repeats: Bool?) -> KeyboardEngine {
        let engine = KeyboardEngine(
            syntheticMarker: 9_930, onMatch: { [log] in log.match($0.name) }, onStatus: { _ in },
            onGestureClick: { _, _ in false }, postRepeat: { [log] in log.press($0) }, installTap: { _, _ in nil })
        let rule = Mapping(
            name: "Page Down", isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 38, modifiers: [.control, .option]),
            action: .init(kind: .sendKeystroke, value: "", keyStroke: pageDown), repeatsWhileHeld: repeats)
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(mappings: [rule])))
        return engine
    }

    /// Sends ⌃⌥J down (or an autorepeat of it) or up; true when it was swallowed.
    private func send(
        _ engine: KeyboardEngine, down: Bool = true, repeat isRepeat: Bool = false,
        flags: CGEventFlags = [.maskControl, .maskAlternate]
    ) throws -> Bool {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 38, keyDown: down))
        event.flags = flags
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        let swallowed = engine.handle(type: down ? .keyDown : .keyUp, event: event) == nil
        engine.executionQueue.sync {}
        return swallowed
    }

    @Test("Holding the keys posts them again directly; only the first press runs as a shortcut")
    func repeatsPostDirectly() throws {
        let engine = engine(repeats: true)
        #expect(try send(engine))
        #expect(log.repeats.isEmpty)
        for _ in 0..<3 { #expect(try send(engine, repeat: true)) }
        #expect(try send(engine, repeat: true, flags: .maskControl))
        #expect(log.matches == ["Page Down"])
        #expect(log.repeats == [pageDown, pageDown, pageDown])
        #expect(try send(engine, down: false))
        #expect(try !send(engine, repeat: true))
        #expect(log.repeats.count == 3)
    }

    @Test("Without the choice, holding the keys does nothing more")
    func offByDefault() throws {
        let engine = engine(repeats: nil)
        #expect(try send(engine))
        #expect(try send(engine, repeat: true))
        #expect(log.matches == ["Page Down"])
        #expect(log.repeats.isEmpty)
    }

    @Test("Switching apps, a new configuration, and pausing stop the repeats")
    func stops() throws {
        let endings: [(KeyboardEngine) -> Void] = [
            { $0.setFrontmostApplication("com.example.NamedByNoRule") },
            { $0.update(snapshot: RuntimeSnapshot(configuration: .init())) },
            { $0.setPaused(true) },
        ]
        for end in endings {
            let engine = engine(repeats: true)
            #expect(try send(engine))
            end(engine)
            _ = try send(engine, repeat: true)
        }
        #expect(log.matches.count == endings.count)
        #expect(log.repeats.isEmpty)
    }
}
