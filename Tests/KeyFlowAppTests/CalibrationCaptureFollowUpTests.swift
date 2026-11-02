import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

/// Lifting early in a stillness or click trial (NF-5): a full release ends the
/// attempt, and the next landing starts a fresh one instead of appending a
/// second touch to the same measurement.
@Suite("Calibration capture follow-up regressions", .serialized)
@MainActor
struct CalibrationCaptureFollowUpTests {
    @Test("A stillness trial lifted early starts over at the next landing (NF-5)")
    func stillnessEarlyLiftStartsOver() throws {
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: try trial(.stillnessRejection))

        let early = touch(into: capture, identifiers: 1...4, start: 0, restFrames: 24)
        let relanded = capture.receive(samples: fingers(11...11), timestamp: 2)
        touch(into: capture, identifiers: 11...14, start: 2, restFrames: 96, skipFirst: true)

        let measurement = try capture.measurement()
        #expect(early.last?.didRelease == true)
        #expect(early.last?.reachedExpectedContacts == true)
        #expect(!relanded.reachedExpectedContacts)
        // Only the second touch: four landing, 96 resting, and four lift frames.
        #expect(measurement.frames.count == 4 + 96 + 4)
        #expect(measurement.frames.filter { $0.contactCount == 0 }.count == 1)
        #expect(measurement.frames.first.map { $0.elapsed == 0 && $0.contactCount == 1 } == true)
        #expect(measurement.identityStayedStable)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
    }

    @Test("A click trial lifted before clicking starts over at the next landing (NF-5)")
    func clickEarlyLiftStartsOver() throws {
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: try trial(.physicalClick))

        let early = touch(into: capture, identifiers: 1...4, start: 0, restFrames: 12)
        land(into: capture, identifiers: 11...14, start: 1)
        _ = capture.receive(samples: fingers(11...14), timestamp: 1.1)
        _ = capture.receivePhysicalClick(phase: .down, fingerCount: 4)
        _ = capture.receive(samples: fingers(11...14), timestamp: 1.2)
        let clicked = capture.receivePhysicalClick(phase: .up, fingerCount: 4)
        let released = lift(from: capture, identifiers: 11...14, start: 1.3)

        let measurement = try capture.measurement()
        #expect(early.last?.didRelease == true)
        #expect(clicked.didCompletePhysicalClick)
        #expect(!clicked.didRelease)
        #expect(released.didRelease)
        #expect(measurement.physicalMouseDownCount == 1)
        #expect(measurement.physicalMouseUpCount == 1)
        #expect(measurement.frames.filter { $0.contactCount == 0 }.count == 1)
        #expect(measurement.identityStayedStable)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
    }

    @Test("A click that arrives just after the release frame completes the released attempt (NF-5)")
    func lateClickUpCompletesReleasedAttempt() throws {
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: try trial(.physicalClick))

        land(into: capture, identifiers: 1...4, start: 0)
        _ = capture.receive(samples: fingers(1...4), timestamp: 0.1)
        _ = capture.receivePhysicalClick(phase: .down, fingerCount: 4)
        let released = lift(from: capture, identifiers: 1...4, start: 0.2)
        let lateUp = capture.receivePhysicalClick(phase: .up, fingerCount: 4)
        let repeatedRelease = capture.receive(samples: [], timestamp: 0.3)

        let measurement = try capture.measurement()
        #expect(released.didRelease)
        #expect(lateUp.didRelease)
        #expect(lateUp.didCompletePhysicalClick)
        #expect(lateUp.reachedExpectedContacts)
        #expect(repeatedRelease.didRelease)
        #expect(measurement.frames.filter { $0.contactCount == 0 }.count == 1)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
    }

    @Test("An early lift in a stillness trial explains itself and restarts the trial clock (NF-5)")
    func stillnessEarlyLiftRestartsTrialClock() async throws {
        let stillness = try GestureCalibrationTrial(
            kind: .stillnessRejection,
            expectedFingerCount: 4,
            maximumDuration: 0.3
        )
        var timing = CalibrationHarness.testTiming
        timing.holdDuration = .seconds(30)
        let harness = try CalibrationHarness(trials: [stillness], timing: timing)

        harness.send(contactCount: 4, reachedExpected: true)
        harness.send(contactCount: 0, release: true, reachedExpected: true)
        try await Task.sleep(for: .milliseconds(450))

        // The first touch would have timed out by now; its clock was stopped.
        #expect(harness.isCollecting)
        #expect(harness.model.retryReason == nil)
        #expect(harness.model.statusMessage == GestureCalibrationModel.earlyLiftMessage(for: stillness))

        harness.send(contactCount: 4, reachedExpected: true)
        await harness.wait { harness.model.retryReason != nil }
        #expect(harness.model.retryReason == .timedOut)
    }

    @Test("A click trial waits for a click after an early lift, then finishes (NF-5)")
    func clickEarlyLiftWaitsForClick() async throws {
        let click = try GestureCalibrationTrial(kind: .physicalClick, expectedFingerCount: 4)
        let harness = try CalibrationHarness(trials: [click])

        harness.send(contactCount: 4, reachedExpected: true)
        harness.send(contactCount: 0, release: true, reachedExpected: true)
        #expect(harness.isCollecting)
        #expect(harness.model.statusMessage == GestureCalibrationModel.earlyLiftMessage(for: click))
        #expect(harness.model.statusMessage.contains("click"))

        send(harness, contactCount: 4, completedClick: true)
        #expect(harness.isCollecting)
        harness.send(contactCount: 0, release: true, reachedExpected: true)
        await harness.wait { !harness.isCollecting }
        #expect(!harness.isCollecting)
    }

    // MARK: Fixtures

    private func trial(_ kind: GestureCalibrationTrialKind) throws -> GestureCalibrationTrial {
        try GestureCalibrationTrial(kind: kind, expectedFingerCount: 4)
    }

    /// A whole touch at 120 Hz: staggered landing, a rest, and a staggered lift.
    @discardableResult
    private func touch(
        into capture: GestureCalibrationCapture,
        identifiers: ClosedRange<Int32>,
        start: TimeInterval,
        restFrames: Int,
        skipFirst: Bool = false
    ) -> [GestureCalibrationLiveSnapshot] {
        var snapshots: [GestureCalibrationLiveSnapshot] = []
        let first = identifiers.lowerBound
        for count in (skipFirst ? 2 : 1)...identifiers.count {
            let time = start + Double(count - 1) * 0.008
            snapshots.append(capture.receive(samples: fingers(first...(first + Int32(count) - 1)), timestamp: time))
        }
        for frame in 0..<restFrames {
            let time = start + 0.04 + Double(frame) / 120
            snapshots.append(capture.receive(samples: fingers(identifiers), timestamp: time))
        }
        snapshots.append(lift(from: capture, identifiers: identifiers, start: start + 0.05 + Double(restFrames) / 120))
        return snapshots
    }

    private func land(into capture: GestureCalibrationCapture, identifiers: ClosedRange<Int32>, start: TimeInterval) {
        let first = identifiers.lowerBound
        for count in 1...identifiers.count {
            _ = capture.receive(
                samples: fingers(first...(first + Int32(count) - 1)),
                timestamp: start + Double(count - 1) * 0.008
            )
        }
    }

    /// Lifts the fingers 12 ms apart and returns the full-release snapshot.
    private func lift(
        from capture: GestureCalibrationCapture,
        identifiers: ClosedRange<Int32>,
        start: TimeInterval
    ) -> GestureCalibrationLiveSnapshot {
        var remaining = Array(identifiers)
        var snapshot: GestureCalibrationLiveSnapshot?
        var time = start
        while !remaining.isEmpty {
            remaining.removeFirst()
            snapshot = capture.receive(samples: remaining.map(finger), timestamp: time)
            time += 0.012
        }
        return snapshot ?? capture.receive(samples: [], timestamp: time)
    }

    private func fingers(_ identifiers: ClosedRange<Int32>) -> [TouchSample] {
        identifiers.map(finger)
    }

    /// Fingers sit in a row; their slot keeps the same place across touches.
    private func finger(_ identifier: Int32) -> TouchSample {
        let slot = Double((identifier - 1) % 10)
        return TouchSample(identifier: identifier, x: 0.4 + slot * 0.05, y: 0.5 + slot * 0.004)
    }

    private func send(_ harness: CalibrationHarness, contactCount: Int, completedClick: Bool) {
        guard let context = harness.model.state.context, let trial = harness.model.currentTrial else { return }
        harness.runtime.onCalibrationSnapshot?(
            GestureCalibrationLiveSnapshot(
                sessionID: context.sessionID,
                trialID: trial.id,
                contactCount: contactCount,
                elapsed: 0.2,
                maximumMovement: 0,
                recognitionPhase: .physicalClick,
                didRelease: false,
                didCompletePhysicalClick: completedClick,
                reachedExpectedContacts: true
            )
        )
    }
}
