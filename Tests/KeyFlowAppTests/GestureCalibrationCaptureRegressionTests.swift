import CoreGraphics
import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

@Suite("Calibration capture regressions", .serialized)
@MainActor
struct GestureCalibrationCaptureRegressionTests {
    @Test("A finger still down from clicking a button is never recorded (CA-1)")
    func waitsForCleanStart() throws {
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: try trial(.tap), initialContactCount: 1)

        let resting = capture.receive(samples: [pointer()], timestamp: 0)
        let joined = capture.receive(samples: fingers(4), timestamp: 0.05)
        #expect(!resting.reachedExpectedContacts)
        #expect(!joined.reachedExpectedContacts)
        #expect(resting.awaitingCleanStart)
        let lifted = capture.receive(samples: [], timestamp: 0.1)
        #expect(!lifted.awaitingCleanStart)
        feedTap(into: capture, start: 0.5)

        let measurement = try capture.measurement()
        #expect(measurement.frames.first.map { $0.elapsed == 0 && $0.contactCount == 1 } == true)
        #expect(measurement.frames.count == tapFrameCount)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
    }

    @Test("A pointer-only touch is discarded instead of failing the trial (CA-1)")
    func incompleteAttemptIsDiscarded() throws {
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: try trial(.tap))

        _ = capture.receive(samples: [pointer()], timestamp: 0)
        _ = capture.receive(samples: [pointer()], timestamp: 0.02)
        let release = capture.receive(samples: [], timestamp: 0.04)
        #expect(release.didRelease)
        #expect(!release.reachedExpectedContacts)
        #expect(release.discardedContactCount == 1)
        feedTap(into: capture, start: 0.3)

        let measurement = try capture.measurement()
        #expect(measurement.frames.count == tapFrameCount)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
    }

    @Test("Starting a trial while a finger rests arms capture only after a lift (CA-1)")
    func monitorPassesCurrentContacts() throws {
        let router = GestureInputRouter()
        let sessionID = UUID()
        let neutral = try trial(.neutralContacts)
        let tap = try trial(.tap)
        let lease = try router.acquireCalibration(sessionID: sessionID, trial: neutral) { _ in }
        let monitor = GestureMonitor(inputRouter: router)
        try monitor.beginCalibrationTrial(sessionID: sessionID, trial: neutral)
        monitor.receive(frame(timestamp: 1.0, count: 1))
        #expect(lease.update(trial: tap))
        try monitor.beginCalibrationTrial(sessionID: sessionID, trial: tap)

        monitor.receive(frame(timestamp: 1.1, count: 1))
        monitor.receive(frame(timestamp: 1.2, count: 0))
        for (offset, count) in [1, 2, 3, 4, 4, 4, 0].enumerated() {
            monitor.receive(frame(timestamp: 1.5 + Double(offset) * 0.03, count: count))
        }

        let measurement = try monitor.calibrationMeasurement(sessionID: sessionID)
        #expect(measurement.frames.map(\.contactCount) == [1, 2, 3, 4, 4, 4, 0])
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
        lease.finish()
    }

    @Test("Event overflow finishes at once and still records the release (CA-5)")
    func eventOverflowRecordsRelease() throws {
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: try trial(.verticalSweep, direction: .up))
        var overflowSnapshot: GestureCalibrationLiveSnapshot?

        for step in 0..<300 {
            let snapshot = capture.receive(
                samples: fingers(4, y: 0.3 + Double(step) * 0.002), timestamp: Double(step) / 60)
            if snapshot.didOverflow, overflowSnapshot == nil { overflowSnapshot = snapshot }
        }
        let release = capture.receive(samples: [], timestamp: 5.1)
        let measurement = try capture.measurement()

        #expect(overflowSnapshot != nil)
        #expect(release.didRelease)
        #expect(measurement.overflowed)
        #expect(measurement.endedWithFullRelease)
        #expect(measurement.observedEvents.last?.event == .verticalEnded)
        #expect(measurement.observedEvents.count <= GestureCalibrationMeasurement.maximumEventCount)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .retry(.captureOverflow))
    }

    @Test("A long rest below the expected count never overflows an attempt (CA-5)")
    func pointerRestDoesNotOverflow() throws {
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: try trial(.tap))

        for step in 0..<(GestureCalibrationMeasurement.maximumFrameCount + 20) {
            let snapshot = capture.receive(samples: [pointer()], timestamp: Double(step) / 60)
            #expect(!snapshot.didOverflow)
        }
        _ = capture.receive(samples: [], timestamp: 9)
        feedTap(into: capture, start: 10)

        let measurement = try capture.measurement()
        #expect(!measurement.overflowed)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
    }

    @Test("Capture keeps derived per-contact offsets by landing order (CA-10)")
    func captureStoresContactOffsets() throws {
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: try trial(.tap))
        feedTap(into: capture, start: 0)

        let measurement = try capture.measurement()
        let full = try #require(measurement.expectedContactFrames.first)
        #expect(full.contacts.map(\.slot) == [0, 1, 2, 3])
        #expect(abs(full.contacts.map(\.x).reduce(0, +)) < 0.000_001)
        let replayed = GestureCalibrationReplay.samples(for: full)
        #expect(replayed.map(\.identifier) == [1, 2, 3, 4])
        #expect(abs(replayed[3].x - fingers(4)[3].x) < 0.000_001)
    }

    @Test("Capture commits vertical movement with the live response delay (CA-10)")
    func captureAppliesResponseDelay() throws {
        let delayed = try GestureCalibrationTrial(
            kind: .verticalSweep,
            expectedFingerCount: 4,
            direction: .up,
            verticalResponseMilliseconds: 200
        )
        let capture = GestureCalibrationCapture(sessionID: UUID(), trial: delayed)

        for step in 0..<40 {
            _ = capture.receive(samples: fingers(4, y: 0.3 + Double(step) * 0.003), timestamp: Double(step) / 60)
        }
        _ = capture.receive(samples: [], timestamp: 1)

        let measurement = try capture.measurement()
        let commit = try #require(measurement.observedEvents.first)
        #expect(commit.elapsed >= 0.2)
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
    }

    private let tapFrameCount = 7

    /// Staggered landing, a short rest, and a full lift.
    private func feedTap(into capture: GestureCalibrationCapture, start: TimeInterval) {
        for (offset, count) in [1, 2, 3, 4, 4, 4, 0].enumerated() {
            _ = capture.receive(samples: fingers(count), timestamp: start + Double(offset) * 0.03)
        }
    }

    private func trial(
        _ kind: GestureCalibrationTrialKind,
        direction: GestureCalibrationDirection? = nil
    ) throws -> GestureCalibrationTrial {
        try GestureCalibrationTrial(kind: kind, expectedFingerCount: 4, direction: direction)
    }

    private func pointer() -> TouchSample {
        TouchSample(identifier: 90, x: 0.7, y: 0.2)
    }

    private func fingers(_ count: Int, y: Double = 0.5) -> [TouchSample] {
        (0..<count).map { TouchSample(identifier: Int32($0 + 1), x: 0.4 + Double($0) * 0.05, y: y) }
    }

    private func frame(timestamp: TimeInterval, count: Int) -> RawTouchFrame {
        RawTouchFrame(
            points: (0..<count).map { index in
                RawTouchPoint(
                    identifier: Int32(index + 1),
                    state: 4,
                    x: CGFloat(0.4 + Double(index) * 0.05),
                    y: 0.5,
                    size: 1
                )
            },
            timestamp: timestamp
        )
    }
}
