import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Event tap regressions", .serialized)
@MainActor
struct EventTapRegressionTests {
    @Test("A consumed click swallows only the mouse-up paired with its mouse-down")
    func mouseUpPairing() throws {
        let engine = clickEngine(consumingFingerCount: 3)
        engine.setGestureContactCount(3)

        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 41)) == nil)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 77)) != nil)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 41)) == nil)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 41)) != nil)
    }

    @Test("Left and right click pairings are independent")
    func independentButtons() throws {
        let engine = clickEngine(consumingFingerCount: 2)
        engine.setGestureContactCount(2)

        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 5)) == nil)
        #expect(engine.handle(type: .rightMouseDown, event: try mouse(.rightMouseDown, number: 6)) == nil)
        #expect(engine.handle(type: .rightMouseUp, event: try mouse(.rightMouseUp, number: 6)) == nil)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 5)) == nil)
    }

    @Test("A disabled or stopped tap forgets pairings it can no longer complete")
    func pairingsClearWhenTapStops() throws {
        let engine = clickEngine(consumingFingerCount: 4)
        engine.setGestureContactCount(4)
        let anyEvent = try mouse(.leftMouseDown, number: 1)

        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 9)) == nil)
        _ = engine.handle(type: .tapDisabledByTimeout, event: anyEvent)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 9)) != nil)

        #expect(engine.handle(type: .rightMouseDown, event: try mouse(.rightMouseDown, number: 10)) == nil)
        engine.stop()
        #expect(engine.handle(type: .rightMouseUp, event: try mouse(.rightMouseUp, number: 10)) != nil)
    }

    @Test("A mouse-up KeyFlow posted itself passes and leaves the real click's pairing armed")
    func syntheticMouseUpPassesFirst() throws {
        let engine = clickEngine(consumingFingerCount: 3)
        engine.setGestureContactCount(3)
        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 50)) == nil)
        let synthetic = try mouse(.leftMouseUp, number: 50)
        synthetic.setIntegerValueField(.eventSourceUserData, value: 9_700)
        #expect(engine.handle(type: .leftMouseUp, event: synthetic) != nil)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 50)) == nil)
    }

    @Test("A tap disabled by user input also forgets held chords and pairings")
    func userInputDisableResets() throws {
        let engine = KeyboardEngine(
            syntheticMarker: 9_704,
            onMatch: { _ in },
            onStatus: { _ in },
            onGestureClick: { _, _ in false }
        )
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(mappings: [shortcut()])))
        #expect(engine.handle(type: .keyDown, event: try key(40, down: true)) == nil)
        _ = engine.handle(type: .tapDisabledByUserInput, event: try key(40, down: true))
        #expect(engine.handle(type: .keyUp, event: try key(40, down: false)) != nil)
        #expect(engine.tapResetCount == 1)
    }

    @Test("A stale pairing expires and a new press replaces it")
    func pairingExpiry() {
        var table = MouseUpSuppressionTable()
        table.suppress(button: .left, eventNumber: 3, timestamp: 100, owner: .gesture(fingerCount: 3))
        let expired = table.takeOwner(button: .left, eventNumber: 3, timestamp: 111)

        table.suppress(button: .left, eventNumber: 4, timestamp: 200, owner: .gesture(fingerCount: 3))
        table.discard(button: .left)
        let replaced = table.takeOwner(button: .left, eventNumber: 4, timestamp: 200.1)

        table.suppress(button: .right, eventNumber: 8, timestamp: 300, owner: .gesture(fingerCount: 2))
        let otherButton = table.takeOwner(button: .left, eventNumber: 8, timestamp: 300.1)
        let paired = table.takeOwner(button: .right, eventNumber: 8, timestamp: 300.1)

        #expect(expired == nil)
        #expect(replaced == nil)
        #expect(otherButton == nil)
        #expect(paired == .gesture(fingerCount: 2))
    }

    @Test("The event tap decides a trackpad click without waiting on the main actor")
    func clickDecisionDoesNotBlockMain() {
        var settings = GestureSettings.default
        settings.screenshot = .init(isEnabled: true, trigger: .threeFingerClick)
        let runtime = AppRuntimeController(syntheticMarker: 9_701)
        runtime.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))
        let engine = runtime.keyboardEngine
        engine.setGestureContactCount(3)
        let decision = DecisionRecorder()
        let finished = DispatchSemaphore(value: 0)

        DispatchQueue.global(qos: .userInteractive).async {
            for (index, type) in [CGEventType.leftMouseDown, .leftMouseUp].enumerated() {
                guard
                    let event = CGEvent(
                        mouseEventSource: nil,
                        mouseType: type,
                        mouseCursorPosition: .zero,
                        mouseButton: .left
                    )
                else { break }
                event.setIntegerValueField(.mouseEventNumber, value: 12)
                decision.record(index, consumed: engine.handle(type: type, event: event) == nil)
            }
            finished.signal()
        }

        // The main thread stays blocked here; a synchronous hop would deadlock.
        #expect(finished.wait(timeout: .now() + 2) == .success)
        #expect(decision.values == [true, true])
    }

    @Test("A consumed shortcut also swallows its key-up and never re-fires on autorepeat")
    func consumedShortcutLifecycle() throws {
        let matches = MatchCounter()
        let engine = KeyboardEngine(
            syntheticMarker: 9_702,
            onMatch: { _ in matches.increment() },
            onStatus: { _ in },
            onGestureClick: { _, _ in false }
        )
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(mappings: [shortcut()])))

        #expect(engine.handle(type: .keyDown, event: try key(40, down: true)) == nil)
        #expect(engine.handle(type: .keyDown, event: try key(40, down: true, repeat: true)) == nil)
        #expect(engine.handle(type: .keyDown, event: try key(40, down: true, repeat: true)) == nil)
        #expect(engine.handle(type: .keyUp, event: try key(40, down: false)) == nil)
        #expect(engine.handle(type: .keyUp, event: try key(40, down: false)) != nil)
        #expect(engine.handle(type: .keyUp, event: try key(41, down: false)) != nil)
        #expect(matches.waitForValue(1))
    }

    @Test("A click after a partial lift is classified by the contacts still down")
    func clickAfterPartialLiftUsesLiveCount() throws {
        var settings = GestureSettings.default
        settings.screenshot = .init(isEnabled: true, trigger: .fourFingerClick)
        let engine = clickEngine(consumingFingerCount: nil)
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))
        let now = ProcessInfo.processInfo.systemUptime

        var staggered = GestureContactLatch()
        _ = staggered.update(contactCount: 4, timestamp: now - 0.01)
        _ = staggered.update(contactCount: 1, timestamp: now - 0.005)
        engine.setGestureContactLatch(staggered)
        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 20)) == nil)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 20)) == nil)

        var settled = GestureContactLatch()
        _ = settled.update(contactCount: 4, timestamp: now - 1)
        _ = settled.update(contactCount: 1, timestamp: now - 0.5)
        engine.setGestureContactLatch(settled)
        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 21)) != nil)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 21)) != nil)
    }

    @Test("The contact latch decays to the live count only after the grace period")
    func contactLatchDecay() {
        var latch = GestureContactLatch()
        _ = latch.update(contactCount: 4, timestamp: 10)
        _ = latch.update(contactCount: 2, timestamp: 10.05)

        #expect(latch.effectiveFingerCount(at: 10.1) == 4)
        #expect(latch.effectiveFingerCount(at: 10.25) == 2)
        #expect(latch.update(contactCount: 3, timestamp: 10.3) == 3)
        #expect(latch.update(contactCount: 0, timestamp: 10.4) == 0)

        _ = latch.update(contactCount: 4, timestamp: 11)
        latch.suspendUntilRelease()
        #expect(latch.update(contactCount: 5, timestamp: 11.1) == nil)
        #expect(latch.effectiveFingerCount(at: 12) == 0)
        _ = latch.update(contactCount: 0, timestamp: 12)
        #expect(latch.update(contactCount: 3, timestamp: 12.1) == 3)
    }

    @Test("A system gesture keeps one suppression decision for its whole stream")
    func systemGestureLifecycleDecision() {
        var latch = SystemGestureSuppressionLatch()
        let events: [(type: UInt32, fingerCount: Int, timestamp: TimeInterval)] = [
            // Touch events before the count is known pass; the count arriving
            // promptly decides the stream.
            (29, 0, 1), (29, 4, 1.01),
            // A count that arrives late keeps the new stream native throughout.
            (29, 0, 2), (29, 4, 2.2), (29, 4, 2.3), (29, 0, 2.31),
            // Begin re-decides; end closes the stream; a different count re-decides.
            (19, 4, 2.32), (20, 4, 2.33), (29, 2, 2.34), (29, 4, 2.35),
        ]
        let decisions = events.map { event in
            latch.shouldSuppress(
                eventType: event.type,
                fingerCount: event.fingerCount,
                timestamp: event.timestamp
            ) { $0 == 4 }
        }

        #expect(decisions == [false, true, false, false, false, false, true, true, false, true])
    }

    @Test("A snapshot change cannot cut a system gesture that is already suppressed")
    func systemGestureDecisionSurvivesSnapshotChange() throws {
        var settings = GestureSettings.default
        settings.volumeAdjustment = .init(isEnabled: true, trigger: .fourFinger)
        let engine = clickEngine(consumingFingerCount: nil)
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))
        engine.setGestureContactCount(4)
        let event = try key(0, down: true)
        let gesture = try #require(CGEventType(rawValue: 29))

        #expect(engine.handle(type: gesture, event: event) == nil)
        engine.update(snapshot: RuntimeSnapshot(configuration: .init()))
        #expect(engine.handle(type: gesture, event: event) == nil)
        engine.setPaused(true)
        #expect(engine.handle(type: gesture, event: event) != nil)
    }

    @Test("Inspection consumes only the armed capture's clicks, through the real tap path")
    func inspectionClickCaptureThroughTap() throws {
        var settings = GestureSettings.default
        settings.screenshot = .init(isEnabled: true, trigger: .threeFingerClick)
        let runtime = AppRuntimeController(syntheticMarker: 9_703)
        runtime.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))
        let engine = runtime.keyboardEngine
        let session = try runtime.beginGestureInspection(
            sessionID: UUID(),
            maximumFramesPerSecond: 30
        )

        for fingerCount in 1...5 {
            engine.setGestureContactCount(fingerCount)
            let down = try mouse(.leftMouseDown, number: Int64(fingerCount))
            #expect(engine.handle(type: .leftMouseDown, event: down) != nil)
        }

        session.setPhysicalClickCapture(fingerCount: 2)
        engine.setGestureContactCount(2)
        #expect(engine.handle(type: .rightMouseDown, event: try mouse(.rightMouseDown, number: 30)) == nil)
        #expect(engine.handle(type: .rightMouseUp, event: try mouse(.rightMouseUp, number: 30)) == nil)
        engine.setGestureContactCount(1)
        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 31)) != nil)

        session.finish()
        engine.setGestureContactCount(2)
        #expect(engine.handle(type: .rightMouseDown, event: try mouse(.rightMouseDown, number: 32)) != nil)
        // Back in normal mode the fixed three-finger click mapping applies again.
        engine.setGestureContactCount(3)
        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 33)) == nil)
    }

    private func clickEngine(consumingFingerCount: Int?) -> KeyboardEngine {
        KeyboardEngine(
            syntheticMarker: 9_700,
            onMatch: { _ in },
            onStatus: { _ in },
            onGestureClick: { fingerCount, phase in
                phase == .up || fingerCount == consumingFingerCount
            }
        )
    }

    private func shortcut() -> Mapping {
        Mapping(
            name: "Open Safari",
            isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 40, modifiers: [.command, .option]),
            action: .init(kind: .launchApplication, value: "com.apple.Safari")
        )
    }

    private func mouse(_ type: CGEventType, number: Int64) throws -> CGEvent {
        let button: CGMouseButton =
            type == .rightMouseDown || type == .rightMouseUp ? .right : .left
        let event = try #require(
            CGEvent(
                mouseEventSource: nil,
                mouseType: type,
                mouseCursorPosition: .zero,
                mouseButton: button
            )
        )
        event.setIntegerValueField(.mouseEventNumber, value: number)
        return event
    }

    private func key(_ code: CGKeyCode, down: Bool, repeat isRepeat: Bool = false) throws -> CGEvent {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down))
        event.flags = [.maskCommand, .maskAlternate]
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        return event
    }
}

private final class DecisionRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var decisions: [Int: Bool] = [:]

    var values: [Bool] { lock.withLock { decisions.keys.sorted().compactMap { decisions[$0] } } }

    func record(_ index: Int, consumed: Bool) {
        lock.withLock { decisions[index] = consumed }
    }
}

private final class MatchCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.withLock { count += 1 }
    }

    /// Matches are delivered on the action queue; wait briefly for them.
    func waitForValue(_ expected: Int) -> Bool {
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline {
            if lock.withLock({ count }) == expected { return true }
            Thread.sleep(forTimeInterval: 0.005)
        }
        return lock.withLock { count } == expected
    }
}
