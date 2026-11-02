import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Calibration evaluation and replay regressions")
struct CalibrationReplayRegressionTests {
    private typealias Trace = CalibrationTraceBuilder

    @Test("A diagonal control must travel meaningfully along the instructed diagonal (CA-8)")
    func diagonalRequiresMeaningfulMotion() {
        func diagonal(_ dx: Double, _ dy: Double) -> GestureCalibrationTrialEvaluation {
            GestureCalibrationTrialEvaluator.evaluate(
                Trace.measurement(
                    kind: .diagonalRejection,
                    direction: .diagonalUpRight,
                    rest: 0.05,
                    motion: .init(dx: dx, dy: dy, duration: 0.3)
                )
            )
        }

        #expect(diagonal(0, 0) == .retry(.insufficientMovement))
        #expect(diagonal(0.012, 0.012) == .retry(.insufficientMovement))
        #expect(diagonal(0.09, 0.021) == .retry(.wrongDirection))
        #expect(diagonal(-0.04, -0.04) == .retry(.wrongDirection))
        let meaningful = Trace.measurement(
            kind: .diagonalRejection,
            direction: .diagonalUpRight,
            rest: 0.05,
            motion: .init(dx: 0.04, dy: 0.04, duration: 0.3)
        )
        #expect(GestureCalibrationTrialEvaluator.evaluate(meaningful) == .accepted(meaningful))
    }

    @Test("A filled capture buffer reports an explicit overflow instead of a timeout (CA-5)")
    func overflowHasItsOwnReason() throws {
        let source = Trace.measurement(kind: .tap, rest: 0.05)
        let overflowed = try GestureCalibrationMeasurement(
            trial: source.trial,
            frames: source.frames,
            observedEvents: source.observedEvents,
            overflowed: true
        )

        #expect(GestureCalibrationTrialEvaluator.evaluate(source) == .accepted(source))
        #expect(GestureCalibrationTrialEvaluator.evaluate(overflowed) == .retry(.captureOverflow))
    }

    @Test("Trial duration starts at the expected contacts, not a resting pointer finger (CA-7)")
    func durationIgnoresLeadingPointerRest() {
        let tap = Trace.measurement(kind: .tap, rest: 0.05, leadingPointerRest: 3, maximumDuration: 2)

        #expect(tap.frames.first?.contactCount == 1)
        #expect((tap.frames.last?.elapsed ?? 0) > tap.trial.maximumDuration)
        #expect(GestureCalibrationTrialEvaluator.evaluate(tap) == .accepted(tap))
    }

    @Test("Replay rebuilds each contact instead of a centroid ring (CA-10)")
    func replayUsesPerContactGeometry() throws {
        // One finger slides 0.028 while the others rest: the centroid moves only
        // a quarter of that, but tap movement is measured per finger.
        let tap = Trace.measurement(kind: .tap, rest: 0.15, slidingFinger: (index: 2, dx: 0.028, dy: 0))
        let strict = GestureRecognitionThresholds(tapMaximumMovement: 0.02)
        let ringOnly = try GestureCalibrationMeasurement(
            trial: tap.trial,
            frames: tap.frames.map(\.withoutContacts),
            observedEvents: tap.observedEvents
        )

        #expect(GestureCalibrationTrialEvaluator.evaluate(tap) == .accepted(tap))
        #expect(
            GestureCalibrationReplay.evaluate(measurements: [tap], thresholds: strict).acceptedIntentionalTrialCount
                == 0)
        #expect(
            GestureCalibrationReplay.evaluate(measurements: [ringOnly], thresholds: strict)
                .acceptedIntentionalTrialCount == 1)
        let frame = try #require(tap.expectedContactFrames.first)
        let samples = GestureCalibrationReplay.samples(for: frame)
        #expect(samples.map(\.identifier) == [1, 2, 3, 4])
        #expect(abs(samples[2].x - (frame.centroidX + frame.contacts[2].x)) < 0.000_000_1)
    }

    @Test("Replay applies the live volume response delay (CA-10)")
    func replayAppliesVerticalResponseDelay() throws {
        func sweep(response: Int) -> GestureCalibrationMeasurement {
            Trace.measurement(
                kind: .verticalSweep,
                direction: .up,
                rest: 0.05,
                motion: .init(dx: 0, dy: 0.066, duration: 0.5),
                verticalResponseMilliseconds: response
            )
        }

        let immediate = GestureCalibrationReplay.evaluate(
            measurements: [sweep(response: 0)], thresholds: .productionDefault)
        let delayed = GestureCalibrationReplay.evaluate(
            measurements: [sweep(response: 250)], thresholds: .productionDefault)

        #expect(try #require(immediate.medianCommitLatency) < 0.15)
        #expect(try #require(delayed.medianCommitLatency) >= 0.25)
        #expect(delayed.acceptedIntentionalTrialCount == 1)
    }

    @Test("A slower or longer commit is a regression unless it buys reliability (CA-3)")
    func responseGate() {
        let baseline = summary(latency: 0.050, travel: 0.0066)
        let slower = summary(latency: 0.067, travel: 0.0066)
        let longer = summary(latency: 0.050, travel: 0.0088)
        let saferButSlower = summary(latency: 0.067, travel: 0.0088, falsePositives: 0)

        #expect(GestureCalibrationReplayComparison(productionDefault: baseline, candidate: baseline).candidateIsNoWorse)
        #expect(!GestureCalibrationReplayComparison(productionDefault: baseline, candidate: slower).candidateIsNoWorse)
        #expect(!GestureCalibrationReplayComparison(productionDefault: baseline, candidate: longer).candidateIsNoWorse)
        let unsafeDefault = summary(latency: 0.050, travel: 0.0066, falsePositives: 1)
        #expect(
            GestureCalibrationReplayComparison(productionDefault: unsafeDefault, candidate: saferButSlower)
                .candidateIsNoWorse)
    }

    @Test("Replay cancellations gate qualification and comparison (CA-14)")
    func cancellationsGate() {
        let clean = summary(latency: 0.05, travel: 0.0066)
        let cancelled = summary(latency: 0.05, travel: 0.0066, cancellations: 1)

        #expect(clean.isQualified)
        #expect(!cancelled.isQualified)
        #expect(!GestureCalibrationReplayComparison(productionDefault: clean, candidate: cancelled).candidateIsNoWorse)
    }

    private func summary(
        latency: TimeInterval,
        travel: Double,
        falsePositives: Int = 0,
        cancellations: Int = 0
    ) -> GestureCalibrationReplaySummary {
        GestureCalibrationReplaySummary(
            evaluatedTrialCount: 4,
            intentionalTrialCount: 2,
            acceptedIntentionalTrialCount: 2,
            negativeControlCount: 2,
            falsePositiveCount: falsePositives,
            wrongDirectionCount: 0,
            wrongAxisCount: 0,
            duplicateTerminalEventCount: 0,
            eventOverflowCount: 0,
            cancellationCount: cancellations,
            rejectedIntentionalTrialCount: 0,
            commits: [
                .init(axis: .vertical, latency: latency, travel: travel),
                .init(axis: .horizontal, latency: 0.05, travel: 0.009),
            ]
        )
    }
}

private extension CalibrationFrameMetric {
    var withoutContacts: CalibrationFrameMetric {
        CalibrationFrameMetric(
            elapsed: elapsed,
            contactCount: contactCount,
            centroidX: centroidX,
            centroidY: centroidY,
            centroidDeltaX: centroidDeltaX,
            centroidDeltaY: centroidDeltaY,
            maximumContactDisplacement: maximumContactDisplacement,
            contactSpread: contactSpread
        )
    }
}
