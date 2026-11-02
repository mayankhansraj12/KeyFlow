import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Custom gesture runtime regressions")
struct CustomGestureRuntimeRegressionTests {
    @Test("Adding a finger after a winner cancels it instead of starting a second gesture")
    func upgradeAfterWinnerCancels() throws {
        let swipe = try translation(fingerCount: 2)
        let tap = try tap(fingerCount: 3)
        var engine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 1, gestures: [swipe, tap])
        )

        _ = engine.process(points: samples(count: 2, x: 0.4), timestamp: 1)
        let committed = engine.process(points: samples(count: 2, x: 0.52), timestamp: 1.1)
        let upgraded = engine.process(points: samples(count: 3, x: 0.52), timestamp: 1.15)
        let held = engine.process(points: samples(count: 3, x: 0.52), timestamp: 1.2)
        let released = engine.process(points: [], timestamp: 1.25)

        #expect(winnerID(committed?.arbitration) == swipe.id)
        #expect(upgraded?.arbitration == .cancelled(swipe.id))
        #expect(held == nil)
        #expect(released == nil)
    }

    @Test("Staggered landing before any winner still restarts at the larger count")
    func upgradeBeforeWinnerRestarts() throws {
        let swipe = try translation(fingerCount: 2)
        let tap = try tap(fingerCount: 3)
        var engine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 2, gestures: [swipe, tap])
        )

        _ = engine.process(points: samples(count: 2, x: 0.4), timestamp: 1)
        let upgraded = engine.process(points: samples(count: 3, x: 0.4), timestamp: 1.02)
        let released = engine.process(points: [], timestamp: 1.1)

        #expect(upgraded?.fingerCount == 3)
        #expect(winnerID(released?.arbitration) == tap.id)
    }

    @Test("Only a click candidate that can still commit claims a physical click")
    func clickOwnerRequiresLiveCandidate() throws {
        let click = try CompiledGesture(
            displayName: "Click",
            fingerCountRange: 2...2,
            primitive: .physicalClick(maximumDuration: 0.5, maximumMovement: 0.04)
        )
        var engine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 3, gestures: [click])
        )
        #expect(engine.physicalClickOwnerFingerCount() == nil)

        _ = engine.process(points: samples(count: 2, x: 0.4), timestamp: 1)
        #expect(engine.physicalClickOwnerFingerCount() == 2)

        _ = engine.process(points: samples(count: 2, x: 0.5), timestamp: 1.1)
        #expect(engine.physicalClickOwnerFingerCount() == nil)
        _ = engine.process(points: [], timestamp: 1.2)

        _ = engine.process(points: samples(count: 2, x: 0.4), timestamp: 2)
        _ = engine.process(points: samples(count: 2, x: 0.4), timestamp: 2.6)
        #expect(engine.physicalClickOwnerFingerCount() == nil)
    }

    @Test("A click the system received ends custom recognition until release")
    func rejectedClickLocksUntilRelease() throws {
        let click = try CompiledGesture(
            displayName: "Click",
            fingerCountRange: 2...2,
            primitive: .physicalClick(maximumDuration: 0.5, maximumMovement: 0.04)
        )
        var engine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 4, gestures: [click])
        )

        _ = engine.process(points: samples(count: 2, x: 0.4), timestamp: 1)
        let rejected = engine.rejectPhysicalClick()
        let ignored = engine.processPhysicalClick(fingerCount: 2, phase: .down, timestamp: 1.05)
        _ = engine.process(points: [], timestamp: 1.1)
        _ = engine.process(points: samples(count: 2, x: 0.4), timestamp: 2)

        #expect(rejected?.arbitration == .noMatch)
        #expect(ignored == nil)
        #expect(engine.physicalClickOwnerFingerCount() == 2)
    }

    private func translation(fingerCount: Int) throws -> CompiledGesture {
        try CompiledGesture(
            displayName: "Right",
            fingerCountRange: fingerCount...fingerCount,
            primitive: .translation(
                direction: .right,
                activationDistance: 0.06,
                minimumDirectionalAlignment: 0.86,
                maximumDuration: 1
            )
        )
    }

    private func tap(fingerCount: Int) throws -> CompiledGesture {
        try CompiledGesture(
            displayName: "Tap",
            fingerCountRange: fingerCount...fingerCount,
            primitive: .tap(maximumDuration: 0.5, maximumMovement: 0.03)
        )
    }

    private func samples(count: Int, x: Double) -> [TouchSample] {
        (0..<count).map { index in
            TouchSample(identifier: Int32(index + 1), x: x + Double(index) * 0.03, y: 0.5)
        }
    }

    private func winnerID(_ arbitration: GestureArbitrationUpdate?) -> UUID? {
        switch arbitration {
        case let .committed(summary), let .changed(summary), let .ended(summary): summary.id
        case .possible, .cancelled, .ambiguous, .noMatch, nil: nil
        }
    }
}
