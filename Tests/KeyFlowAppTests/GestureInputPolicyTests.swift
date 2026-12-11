import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Gesture input policies", .serialized)
@MainActor
struct GestureInputPolicyTests {
    @Test("Capture policies observe low contacts only for explicit tools or enabled definitions")
    func rawTouchCapturePolicy() {
        #expect(RawMultitouchCapturePolicy.normal().movementContactCounts == [3, 4, 5])
        #expect(
            RawMultitouchCapturePolicy.normal(movementContactCounts: [1, 4])
                .movementContactCounts == [1, 4]
        )
        #expect(
            RawMultitouchCapturePolicy.normal(movementContactCounts: [0, 9])
                .movementContactCounts.isEmpty
        )
        #expect(RawMultitouchCapturePolicy.normal(movementContactCounts: []).movementContactCounts.isEmpty)
        #expect(RawMultitouchCapturePolicy.inspection.movementContactCounts == [1, 2, 3, 4, 5])
        #expect(RawMultitouchCapturePolicy.inspection.stationaryContactCounts == [1, 2, 3, 4, 5])
        #expect(RawMultitouchCapturePolicy.calibration.stationaryContactCounts == [1, 2, 3, 4, 5])
    }

    @Test("Normal capture samples stationary frames only for an enabled Hold definition")
    func holdCapturePolicy() throws {
        let hold = try CompiledGesture(
            displayName: "Hold",
            fingerCountRange: 2...2,
            primitive: .hold(
                minimumDuration: 0.5,
                maximumMovement: 0.03,
                maximumDuration: 1
            )
        )
        let monitor = GestureMonitor()

        monitor.updateCustomGestureSnapshot(
            try CompiledGestureSnapshot(generation: 1, gestures: [hold])
        )
        #expect(monitor.normalCapturePolicy.movementContactCounts == [2, 3, 4, 5])
        #expect(monitor.normalCapturePolicy.stationaryContactCounts == [2])

        monitor.updateCustomGestureSnapshot(.empty)
        #expect(monitor.normalCapturePolicy == .normal())
    }

    @Test("Low-contact custom demand does not subscribe unrelated contact counts")
    func exactCustomCaptureDemand() throws {
        let oneFinger = try CompiledGesture(
            displayName: "One Finger",
            fingerCountRange: 1...1,
            primitive: .translation(
                direction: .right,
                activationDistance: 0.05,
                minimumDirectionalAlignment: 0.85,
                maximumDuration: 1
            )
        )
        let monitor = GestureMonitor()

        monitor.updateCustomGestureSnapshot(
            try CompiledGestureSnapshot(generation: 1, gestures: [oneFinger]),
            fixedGestureContactCounts: [4]
        )

        #expect(monitor.normalCapturePolicy.movementContactCounts == [1, 4])
        #expect(!monitor.normalCapturePolicy.capturesMovement(contactCount: 2))
        #expect(!monitor.normalCapturePolicy.capturesMovement(contactCount: 3))
        #expect(!monitor.normalCapturePolicy.capturesMovement(contactCount: 5))
    }

    @Test("An explicit one-finger custom click owner receives and pairs both mouse phases")
    func oneFingerCustomClickIsConsumed() {
        let recorder = PhysicalClickPhaseRecorder()
        let engine = KeyboardEngine(
            syntheticMarker: 42,
            onMatch: { _ in },
            onStatus: { _ in },
            onGestureClick: { fingerCount, phase in
                guard fingerCount == 1 else { return false }
                recorder.record(phase)
                return true
            }
        )
        engine.setGestureContactCount(1)
        guard
            let down = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDown,
                mouseCursorPosition: .zero,
                mouseButton: .left
            ),
            let up = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseUp,
                mouseCursorPosition: .zero,
                mouseButton: .left
            )
        else {
            Issue.record("Could not create mouse events")
            return
        }

        #expect(engine.handle(type: .leftMouseDown, event: down) == nil)
        #expect(engine.handle(type: .leftMouseUp, event: up) == nil)
        #expect(recorder.values == [.down, .up])
    }

    @Test("A two-finger custom click supports the trackpad secondary-click event pair")
    func twoFingerSecondaryClickIsConsumed() {
        let recorder = PhysicalClickPhaseRecorder()
        let engine = KeyboardEngine(
            syntheticMarker: 42,
            onMatch: { _ in },
            onStatus: { _ in },
            onGestureClick: { fingerCount, phase in
                guard fingerCount == 2 else { return false }
                recorder.record(phase)
                return true
            }
        )
        engine.setGestureContactCount(2)
        guard
            let down = CGEvent(
                mouseEventSource: nil,
                mouseType: .rightMouseDown,
                mouseCursorPosition: .zero,
                mouseButton: .right
            ),
            let up = CGEvent(
                mouseEventSource: nil,
                mouseType: .rightMouseUp,
                mouseCursorPosition: .zero,
                mouseButton: .right
            )
        else {
            Issue.record("Could not create secondary mouse events")
            return
        }

        #expect(engine.handle(type: .rightMouseDown, event: down) == nil)
        #expect(engine.handle(type: .rightMouseUp, event: up) == nil)
        #expect(recorder.values == [.down, .up])
    }
}

private final class PhysicalClickPhaseRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var phases: [GesturePhysicalClickPhase] = []

    var values: [GesturePhysicalClickPhase] { lock.withLock { phases } }

    func record(_ phase: GesturePhysicalClickPhase) {
        lock.withLock { phases.append(phase) }
    }
}
