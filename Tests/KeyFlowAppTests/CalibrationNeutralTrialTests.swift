import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

/// A resting-contacts trial finishes only when its hold completes. Lifting
/// first discards that touch, explains why, and waits for a fresh landing,
/// as a stillness or click trial does.
@Suite("Calibration neutral trial early lift", .serialized)
@MainActor
struct CalibrationNeutralTrialTests {
    @Test("Lifting before a resting trial's hold completes starts the trial over")
    func neutralEarlyLiftStartsOver() async throws {
        let neutral = try GestureCalibrationTrial(
            kind: .neutralContacts,
            expectedFingerCount: 4,
            maximumDuration: 2
        )
        var timing = CalibrationHarness.testTiming
        timing.holdDuration = .milliseconds(300)
        let harness = try CalibrationHarness(trials: [neutral], timing: timing)
        let context = try #require(harness.model.state.context)
        let trial = try #require(harness.model.currentTrial)
        let capture = GestureCalibrationCapture(sessionID: context.sessionID, trial: trial)

        // A 0.15 s touch: far shorter than the hold, but 18 frames at 120 Hz.
        touch(capture, harness, identifiers: 1...4, start: 0, restFrames: 18, lift: true)

        #expect(harness.isCollecting)
        #expect(harness.model.retryReason == nil)
        #expect(harness.model.statusMessage == GestureCalibrationModel.earlyLiftMessage(for: trial))

        // The next touch rests until the hold completes and finishes the trial.
        touch(capture, harness, identifiers: 11...14, start: 1, restFrames: 24, lift: false)
        await harness.wait { !harness.isCollecting }

        #expect(!harness.isCollecting)
        let measurement = try capture.measurement()
        #expect(measurement.frames.first?.contactCount == 1)
        #expect(!measurement.frames.contains { $0.contactCount == 0 })
        #expect(measurement.expectedContactFrames.count == 24 + 1)
    }

    /// Feeds a staggered landing, a rest, and optionally a staggered lift at
    /// 120 Hz into the real capture, forwarding every snapshot to the model.
    private func touch(
        _ capture: GestureCalibrationCapture,
        _ harness: CalibrationHarness,
        identifiers: ClosedRange<Int32>,
        start: TimeInterval,
        restFrames: Int,
        lift: Bool
    ) {
        var frames: [(TimeInterval, [TouchSample])] = []
        let all = Array(identifiers)
        for count in 1...all.count {
            frames.append((start + Double(count - 1) * 0.008, all.prefix(count).map(finger)))
        }
        for frame in 0..<restFrames {
            frames.append((start + 0.03 + Double(frame) / 120, all.map(finger)))
        }
        if lift {
            let liftStart = start + 0.04 + Double(restFrames) / 120
            for lifted in 1...all.count {
                frames.append((liftStart + Double(lifted - 1) * 0.012, all.dropFirst(lifted).map(finger)))
            }
        }
        for (time, samples) in frames {
            harness.runtime.onCalibrationSnapshot?(capture.receive(samples: samples, timestamp: time))
        }
    }

    private func finger(_ identifier: Int32) -> TouchSample {
        let slot = Double((identifier - 1) % 10)
        return TouchSample(identifier: identifier, x: 0.4 + slot * 0.05, y: 0.5 + slot * 0.004)
    }
}
