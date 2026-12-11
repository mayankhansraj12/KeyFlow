import CoreGraphics
import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

/// NF-1: a consumed click is a prediction from the last processed frame. It fails
/// open when that state is stale, and a consumed click whose candidate then fails
/// without any action is handed back only when that is safe.
@Suite("Click prediction freshness", .serialized)
@MainActor
struct ClickPredictionFreshnessTests {
    @Test("A predicted click is consumed only while recognition is fresh and nothing is queued")
    func gateFailsOpenOnStaleState() {
        let gate = GesturePhysicalClickGate(router: GestureInputRouter())
        let owner = GesturePhysicalClickGate.NormalClickOwner(fingerCount: 2, isCommitted: false)
        gate.publishNormalRecognition(clickOwner: owner, processedFrameTimestamp: 1)
        #expect(gate.consumesClick(fingerCount: 2, timestamp: 1.03))
        #expect(!gate.consumesClick(fingerCount: 3, timestamp: 1.03))
        #expect(!gate.consumesClick(fingerCount: 2, timestamp: 1.2))

        // A frame waiting in the mailbox makes the prediction stale until processed.
        gate.frameQueued(timestamp: 1.04, hostTime: 100)
        #expect(!gate.consumesClick(fingerCount: 2, timestamp: 1.04))
        gate.publishNormalRecognition(clickOwner: owner, processedFrameTimestamp: 1.04, processedQueuedFrames: 1)
        #expect(gate.consumesClick(fingerCount: 2, timestamp: 1.05))
        // Without its own stamp a click converts host time with the newest frame offset.
        #expect(gate.consumesClick(fingerCount: 2, hostTime: 100.03))
        #expect(!gate.consumesClick(fingerCount: 2, hostTime: 100.3))

        // Coalesced or discarded frames stop counting as pending.
        gate.frameQueued(timestamp: 1.06, hostTime: 100.02)
        gate.frameQueued(timestamp: 1.07, hostTime: 100.03)
        gate.queuedFramesDropped(1)
        #expect(!gate.consumesClick(fingerCount: 2, timestamp: 1.07))
        gate.publishNormalRecognition(clickOwner: owner, processedFrameTimestamp: 1.07, processedQueuedFrames: 1)
        #expect(gate.consumesClick(fingerCount: 2, timestamp: 1.08))

        // A custom gesture that already won the lifecycle keeps its click even when stale.
        let committed = GesturePhysicalClickGate.NormalClickOwner(fingerCount: 2, isCommitted: true)
        gate.publishNormalRecognition(clickOwner: committed, processedFrameTimestamp: 1)
        gate.frameQueued(timestamp: 2, hostTime: 101)
        #expect(gate.consumesClick(fingerCount: 2, timestamp: 3))
    }

    @Test("The recognition queue accounts for every queued frame, including coalesced ones")
    func queuedFramesAreAccountedFor() throws {
        let gate = GesturePhysicalClickGate(router: GestureInputRouter())
        let engine = NormalGestureRecognitionEngine(clickGate: gate) { _ in }
        _ = engine.updateSnapshot(
            try CompiledGestureSnapshot(generation: 1, gestures: [try clickGesture()]),
            fixedGestureContactCounts: [],
            lockUntilRelease: false,
            contactCount: 0
        )
        for index in 0..<40 {
            engine.enqueue(RawTouchFrame(points: points(x: 0.4), timestamp: 1 + Double(index) / 1_000))
        }
        let metrics = engine.metricsSnapshot()
        #expect(metrics.processedFrames + metrics.coalescedFrames == 40)
        #expect(gate.consumesClick(fingerCount: 2, timestamp: 1.05))
    }

    @Test("A click long after the last processed frame reaches the system")
    func staleClickIsNotConsumed() throws {
        let monitor = GestureMonitor()
        var updates: [CustomGestureRuntimeUpdate] = []
        monitor.onCustomGesture = { updates.append($0) }
        let click = try clickGesture()
        monitor.updateCustomGestureSnapshot(
            try CompiledGestureSnapshot(generation: 1, gestures: [click]),
            fixedGestureContactCounts: []
        )
        monitor.receive(RawTouchFrame(points: points(x: 0.4), timestamp: 1))

        #expect(!monitor.handlePhysicalClick(fingerCount: 2, phase: .down, timestamp: 1.2))
        #expect(!updates.contains { $0.arbitration.committedID == click.id })
    }

    @Test("A consumed click whose candidate already failed is reported once for hand-back")
    func mispredictedClickIsReported() throws {
        let monitor = GestureMonitor()
        var rejected = 0
        monitor.onConsumedClickRejected = { rejected += 1 }
        monitor.updateCustomGestureSnapshot(
            try CompiledGestureSnapshot(generation: 1, gestures: [try clickGesture()]),
            fixedGestureContactCounts: []
        )
        monitor.receive(RawTouchFrame(points: points(x: 0.4), timestamp: 1))
        // The candidate fails on movement the event tap has not yet seen processed.
        monitor.receive(RawTouchFrame(points: points(x: 0.6), timestamp: 1.01))
        monitor.physicalClickGate.publishNormalRecognition(
            clickOwner: .init(fingerCount: 2, isCommitted: false),
            processedFrameTimestamp: 1
        )

        #expect(monitor.handlePhysicalClick(fingerCount: 2, phase: .down, timestamp: 1.02))
        #expect(monitor.handlePhysicalClick(fingerCount: 2, phase: .up, timestamp: 1.05))
        monitor.receive(RawTouchFrame(points: [], timestamp: 1.1))
        #expect(rejected == 1)

        // A click the candidate accepts fires its action and is never handed back.
        monitor.receive(RawTouchFrame(points: points(x: 0.4), timestamp: 2))
        #expect(monitor.handlePhysicalClick(fingerCount: 2, phase: .down, timestamp: 2.02))
        #expect(monitor.handlePhysicalClick(fingerCount: 2, phase: .up, timestamp: 2.05))
        monitor.receive(RawTouchFrame(points: [], timestamp: 2.1))
        #expect(rejected == 1)
    }

    @Test("Only a lone consumed click with no action in its lifecycle is handed back")
    func outcomeRequiresOneClickAndNoAction() {
        let id = UUID()
        func result(
            _ arbitration: GestureArbitrationUpdate?, contactCount: Int = 2, fixed: [GestureRecognitionEvent] = []
        )
            -> NormalGestureRecognitionResult
        {
            NormalGestureRecognitionResult(
                generation: 1,
                contactCount: contactCount,
                customUpdate: arbitration.map {
                    CustomGestureRuntimeUpdate(
                        snapshotGeneration: 1, fingerCount: 2, initialZone: .center, arbitration: $0)
                },
                fixedEvents: fixed
            )
        }
        let alive = GestureArbitrationUpdate.possible([
            GestureCandidateSummary(id: id, displayName: "Click", status: .possible, progress: 0.5, specificity: 1)
        ])

        var outcome = ConsumedClickOutcome()
        func observe(_ results: [(NormalGestureRecognitionResult, Bool)]) -> [Bool] {
            results.map { outcome.observe($0.0, consumedClickDown: $0.1) }
        }
        let winner = GestureArbitrationUpdate.committed(
            GestureCandidateSummary(id: id, displayName: "Click", status: .committed, progress: 1, specificity: 1)
        )

        #expect(
            observe([(result(alive), true), (result(alive), false), (result(.noMatch, contactCount: 0), false)]) == [
                false, false, true,
            ])
        // Two consumed clicks in one lifecycle are never replayed.
        #expect(
            observe([(result(alive), true), (result(alive), true), (result(.noMatch, contactCount: 0), false)]) == [
                false, false, false,
            ])
        // Neither is a click after a built-in event that may have acted.
        #expect(
            observe([
                (result(nil, fixed: [.discrete(.threeFingerTap)]), false), (result(nil), true),
                (result(nil, contactCount: 0), false),
            ]) == [false, false, false])
        // Nor one whose candidate won.
        #expect(
            observe([(result(alive), true), (result(winner), false), (result(.cancelled(id), contactCount: 0), false)])
                == [false, false, false])
        // A consumed click no candidate took is reported at once.
        #expect(observe([(result(nil), true)]) == [true])
    }

    @Test("A replay happens only promptly, in place, and before any other input")
    func redeliveryIsBounded() {
        let click = RedeliverableClick(
            button: .left, eventNumber: 4, location: CGPoint(x: 10, y: 20), clickState: 2, flags: 0, downTime: 100)
        let here = CGPoint(x: 11, y: 21)

        func replay(
            upAt upLocation: CGPoint? = nil,
            rejectAt time: TimeInterval,
            pointer: CGPoint = CGPoint(x: 11, y: 21),
            invalidated: Bool = false
        ) -> [RedeliverableClick?] {
            var redelivery = ConsumedClickRedelivery()
            redelivery.consumed(click)
            if invalidated { redelivery.invalidate() }
            var replays: [RedeliverableClick?] = []
            if let upLocation {
                replays.append(redelivery.mouseUp(button: .left, eventNumber: 4, location: upLocation, time: 100.1))
            }
            replays.append(redelivery.reject(time: time, pointer: pointer))
            replays.append(redelivery.mouseUp(button: .left, eventNumber: 4, location: pointer, time: max(time, 100.1)))
            return replays
        }

        // Rejected before the up: replayed at the up.
        #expect(replay(rejectAt: 100.05) == [nil, click])
        // Rejected after the up: replayed at once, and only once.
        #expect(replay(upAt: here, rejectAt: 100.2) == [nil, click, nil])
        // Too late, moved, dragged or interrupted: never.
        #expect(replay(upAt: here, rejectAt: 100.6) == [nil, nil, nil])
        #expect(replay(upAt: here, rejectAt: 100.2, pointer: CGPoint(x: 30, y: 20)) == [nil, nil, nil])
        #expect(replay(rejectAt: 100.05, pointer: CGPoint(x: 60, y: 20)) == [nil, nil])
        #expect(replay(rejectAt: 100.05, invalidated: true) == [nil, nil])
    }

    @Test("The event tap replays a rejected gesture click as a marked pair, never a fixed one")
    func eventTapReplaysRejectedGestureClicks() throws {
        let replays = ReplayRecorder()
        let engine = KeyboardEngine(
            syntheticMarker: 9_810,
            onMatch: { _ in },
            onStatus: { _ in },
            onGestureClick: { fingerCount, _ in fingerCount == 2 },
            replayClick: { replays.record($0) },
            pointerLocation: { CGPoint(x: 10, y: 20) }
        )
        var settings = GestureSettings.default
        settings.screenshot = .init(isEnabled: true, trigger: .threeFingerClick)
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))
        engine.setGestureContactCount(2)

        // Rejected before its up: the replay replaces the up.
        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 5, clickState: 2)) == nil)
        engine.redeliverRejectedGestureClick()
        #expect(replays.values.isEmpty)
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 5)) == nil)
        #expect(replays.values.map(\.clickState) == [2])
        #expect(replays.values.first?.location == CGPoint(x: 10, y: 20))

        // Rejected after its up: replayed at once.
        #expect(engine.handle(type: .rightMouseDown, event: try mouse(.rightMouseDown, number: 6)) == nil)
        #expect(engine.handle(type: .rightMouseUp, event: try mouse(.rightMouseUp, number: 6)) == nil)
        engine.redeliverRejectedGestureClick()
        #expect(replays.values.map(\.button) == [.left, .right])

        // A key press in between keeps the click consumed.
        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 7)) == nil)
        let key = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
        #expect(engine.handle(type: .keyDown, event: key) != nil)
        engine.redeliverRejectedGestureClick()
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 7)) == nil)
        #expect(replays.values.count == 2)

        // A click consumed by a fixed mapping already acted and is never replayed.
        engine.setGestureContactCount(3)
        #expect(engine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 8)) == nil)
        engine.redeliverRejectedGestureClick()
        #expect(engine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 8)) == nil)
        #expect(replays.values.count == 2)
    }

    @Test("The runtime hands a rejected click from recognition to the event tap")
    func runtimeWiresRejectionToTheTap() throws {
        let replays = ReplayRecorder()
        let runtime = AppRuntimeController(syntheticMarker: 9_811)
        runtime.keyboardEngine = KeyboardEngine(
            syntheticMarker: 9_811,
            onMatch: { _ in },
            onStatus: { _ in },
            onGestureClick: { _, _ in true },
            replayClick: { replays.record($0) },
            pointerLocation: { CGPoint(x: 10, y: 20) }
        )
        runtime.keyboardEngine.setGestureContactCount(2)
        #expect(runtime.keyboardEngine.handle(type: .leftMouseDown, event: try mouse(.leftMouseDown, number: 9)) == nil)
        #expect(runtime.keyboardEngine.handle(type: .leftMouseUp, event: try mouse(.leftMouseUp, number: 9)) == nil)

        runtime.gestureMonitor.onConsumedClickRejected?()
        #expect(replays.values.count == 1)
    }

    private func clickGesture() throws -> CompiledGesture {
        try CompiledGesture(
            displayName: "Click",
            fingerCountRange: 2...2,
            primitive: .physicalClick(maximumDuration: 0.5, maximumMovement: 0.04)
        )
    }

    private func points(x: Double) -> [RawTouchPoint] {
        (0..<2).map { RawTouchPoint(identifier: Int32($0 + 1), state: 4, x: x + Double($0) * 0.05, y: 0.5, size: 1) }
    }

    private func mouse(_ type: CGEventType, number: Int64, clickState: Int64 = 1) throws -> CGEvent {
        let button: CGMouseButton = type == .rightMouseDown || type == .rightMouseUp ? .right : .left
        let event = try #require(
            CGEvent(
                mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: 10, y: 20), mouseButton: button)
        )
        event.setIntegerValueField(.mouseEventNumber, value: number)
        event.setIntegerValueField(.mouseEventClickState, value: clickState)
        return event
    }
}

private final class ReplayRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var clicks: [RedeliverableClick] = []

    var values: [RedeliverableClick] { lock.withLock { clicks } }

    func record(_ click: RedeliverableClick) { lock.withLock { clicks.append(click) } }
}
