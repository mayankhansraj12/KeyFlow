import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

/// Stands in for an event tap: a run-loop source that never delivers anything.
private final class FakeEventTap: InstalledEventTap, @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = true
    private var invalidated = false
    let mask: CGEventMask

    init(mask: CGEventMask) { self.mask = mask }

    var isEnabled: Bool { lock.withLock { enabled && !invalidated } }
    var isInvalidated: Bool { lock.withLock { invalidated } }
    func setEnabled(_ enabled: Bool) { lock.withLock { self.enabled = enabled } }
    func invalidate() { lock.withLock { invalidated = true } }
    func makeRunLoopSource() -> CFRunLoopSource? {
        var context = CFRunLoopSourceContext()
        context.perform = { _ in }
        return CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &context)
    }
}

/// A disabled tap that can't be enabled again and runs a hook when asked.
private final class DisabledTap: InstalledEventTap, @unchecked Sendable {
    private let onQuery: @Sendable () -> Void

    init(onQuery: @escaping @Sendable () -> Void = {}) { self.onQuery = onQuery }

    var isEnabled: Bool {
        onQuery()
        return false
    }
    func setEnabled(_: Bool) {}
    func makeRunLoopSource() -> CFRunLoopSource? { nil }
    func invalidate() {}
}

/// Hands out fake taps and records them, with a hook that runs on the tap
/// thread while a tap is being installed.
private final class FakeTapFactory: @unchecked Sendable {
    private let lock = NSLock()
    private var installed: [FakeEventTap] = []
    private var attempts = 0
    private var refuses = false
    private var hook: (@Sendable (Int, KeyboardEngine) -> Void)?

    var taps: [FakeEventTap] { lock.withLock { installed } }
    var attemptCount: Int { lock.withLock { attempts } }
    func setRefuses(_ value: Bool) { lock.withLock { refuses = value } }
    func onInstall(_ hook: @escaping @Sendable (_ attempt: Int, KeyboardEngine) -> Void) {
        lock.withLock { self.hook = hook }
    }

    var install: EventTapInstaller {
        { [self] mask, engine in
            let (attempt, hook) = lock.withLock {
                attempts += 1
                return (attempts, self.hook)
            }
            hook?(attempt, engine)
            return lock.withLock {
                guard !refuses else { return nil }
                let tap = FakeEventTap(mask: mask)
                installed.append(tap)
                return tap
            }
        }
    }
}

private final class StatusLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [KeyboardEngineStatus] = []
    var all: [KeyboardEngineStatus] { lock.withLock { values } }
    func append(_ status: KeyboardEngineStatus) { lock.withLock { values.append(status) } }
}

@Suite("Event tap replacement", .serialized)
struct EventTapReplacementTests {
    private let factory = FakeTapFactory()
    private let statuses = StatusLog()
    private let plain = KeyboardEngine.eventMask(for: [])
    private let withModifiers = KeyboardEngine.eventMask(for: .modifierChanges)

    private func makeEngine() -> KeyboardEngine {
        KeyboardEngine(
            syntheticMarker: 9_920, onMatch: { _ in }, onStatus: { [statuses] in statuses.append($0) },
            onGestureClick: { _, _ in false }, installTap: factory.install)
    }

    private static func snapshot(taps: Bool) -> RuntimeSnapshot {
        let action = ActionDefinition(kind: .launchApplication, value: "com.apple.Safari")
        var mappings = [Mapping(name: "Chord", isEnabled: true, action: action)]
        if taps {
            mappings.append(Mapping(name: "Tap", isEnabled: true, trigger: .modifierTap(.rightCommand), action: action))
        }
        return RuntimeSnapshot(configuration: .init(mappings: mappings))
    }

    /// Whether `condition` becomes true within ten seconds.
    private func eventually(_ condition: () -> Bool) -> Bool {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.002)
        }
        return true
    }

    private func chord(down: Bool) throws -> CGEvent {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 40, keyDown: down))
        event.flags = [.maskCommand, .maskAlternate]
        return event
    }

    @Test("Turning a modifier-tap shortcut on and off swaps the tap in place, without a status change")
    func swapsInPlace() throws {
        let engine = makeEngine()
        engine.update(snapshot: Self.snapshot(taps: false))
        engine.start()
        #expect(eventually { statuses.all == [.starting, .running] })
        #expect(engine.handle(type: .keyDown, event: try chord(down: true)) == nil)

        engine.update(snapshot: Self.snapshot(taps: true))
        #expect(eventually { factory.taps.count == 2 && factory.taps[0].isInvalidated })
        #expect(factory.taps.map(\.mask) == [plain, withModifiers])
        #expect(!factory.taps[0].isEnabled)
        #expect(factory.taps[1].isEnabled)
        // The chord swallowed through the old tap is still released silently.
        #expect(engine.handle(type: .keyUp, event: try chord(down: false)) == nil)

        engine.update(snapshot: Self.snapshot(taps: true))
        engine.update(snapshot: Self.snapshot(taps: false))
        #expect(eventually { factory.taps.count == 3 && factory.taps[1].isInvalidated })
        #expect(factory.taps[2].mask == plain)
        #expect(statuses.all == [.starting, .running])

        engine.stop()
        #expect(eventually { factory.taps[2].isInvalidated })
        #expect(statuses.all == [.starting, .running, .stopped])
    }

    @Test("When macOS refuses the new tap the old one keeps working, and a health check tries again")
    func refusal() {
        let engine = makeEngine()
        engine.start()
        #expect(eventually { statuses.all.last == .running })
        factory.setRefuses(true)
        engine.update(snapshot: Self.snapshot(taps: true))
        #expect(eventually { factory.attemptCount == 2 })
        #expect(factory.taps.count == 1)
        #expect(factory.taps[0].isEnabled)
        factory.setRefuses(false)
        #expect(engine.reenableEventTapIfNeeded())
        #expect(eventually { factory.taps.count == 2 && factory.taps[0].isInvalidated })
        #expect(factory.taps[1].mask == withModifiers)
        #expect(statuses.all == [.starting, .running])
        engine.stop()
    }

    @Test("A health check fails for a tap that stays disabled, but not for one replaced during the check")
    func replacedDuringHealthCheck() {
        let broken = makeEngine()
        broken.eventTap = DisabledTap()
        #expect(!broken.reenableEventTapIfNeeded())
        let engine = makeEngine()
        let replacement = FakeEventTap(mask: withModifiers)
        engine.eventTap = DisabledTap { [weak engine] in
            engine?.lock.withLock { engine?.eventTap = replacement }
        }
        #expect(engine.reenableEventTapIfNeeded())
        #expect(replacement.isEnabled)
    }

    @Test("A need that arises before or during start-up is met without an extra restart")
    func needBeforeRunning() {
        let early = makeEngine()
        early.update(snapshot: Self.snapshot(taps: true))
        early.start()
        #expect(eventually { statuses.all.last == .running })
        #expect(factory.taps.map(\.mask) == [withModifiers])
        early.stop()

        // The snapshot changes after the first mask was built.
        let during = makeEngine()
        let expected = factory.attemptCount + 1
        factory.onInstall { attempt, engine in
            if attempt == expected { engine.update(snapshot: Self.snapshot(taps: true)) }
        }
        during.start()
        #expect(eventually { factory.taps.count == 3 && factory.taps[1].isInvalidated })
        #expect(factory.taps.suffix(2).map(\.mask) == [plain, withModifiers])
        during.stop()
        #expect(eventually { factory.taps.allSatisfy(\.isInvalidated) })
    }

    @Test("A need that is gone again before the swap ends puts the plain tap back")
    func needChangesDuringSwap() {
        let engine = makeEngine()
        factory.onInstall { attempt, engine in
            if attempt == 2 { engine.update(snapshot: Self.snapshot(taps: false)) }
        }
        engine.start()
        #expect(eventually { statuses.all.last == .running })
        engine.update(snapshot: Self.snapshot(taps: true))
        #expect(eventually { factory.taps.count == 3 && factory.taps[1].isInvalidated })
        #expect(factory.taps.map(\.mask) == [plain, withModifiers, plain])
        #expect(factory.taps[2].isEnabled)
        engine.stop()
    }

    @Test("Stopping while a swap is under way leaves no tap behind")
    func stopDuringSwap() {
        let engine = makeEngine()
        factory.onInstall { attempt, engine in
            if attempt == 2 { engine.stop() }
        }
        engine.start()
        #expect(eventually { statuses.all.last == .running })
        engine.update(snapshot: Self.snapshot(taps: true))
        #expect(eventually { factory.taps.count == 2 && factory.taps.allSatisfy(\.isInvalidated) })
        #expect(engine.lock.withLock { engine.eventTap == nil && engine.runLoop == nil })
        #expect(statuses.all == [.starting, .running, .stopped])
    }

    @Test("Starting, stopping, and changing the need from several threads ends with one matching tap")
    func concurrentChanges() {
        let engine = makeEngine()
        DispatchQueue.concurrentPerform(iterations: 60) { step in
            switch step % 4 {
            case 0: engine.start()
            case 1: engine.stop()
            default: engine.update(snapshot: Self.snapshot(taps: step % 4 == 2))
            }
        }
        engine.start()
        engine.update(snapshot: Self.snapshot(taps: true))
        #expect(
            eventually {
                let live = factory.taps.filter { !$0.isInvalidated }
                return live.count == 1 && live[0].mask == withModifiers && live[0].isEnabled
            })
        engine.stop()
        #expect(eventually { factory.taps.allSatisfy(\.isInvalidated) })
    }
}
