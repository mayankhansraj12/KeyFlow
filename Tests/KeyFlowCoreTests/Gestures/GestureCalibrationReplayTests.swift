import Testing

@testable import KeyFlowCore

@Suite("Gesture calibration replay")
struct GestureCalibrationReplayTests {
    @Test("Production and candidate replay are deterministic for labelled trials")
    func deterministicReplay() {
        let measurements = GestureCalibrationFixtures.completeMeasurements()
        let first = GestureCalibrationReplay.compare(
            measurements: measurements,
            candidate: .productionDefault
        )
        let second = GestureCalibrationReplay.compare(
            measurements: measurements,
            candidate: .productionDefault
        )

        #expect(first == second)
        #expect(first.productionDefault == first.candidate)
        #expect(!first.candidate.isQualified)
        #expect(first.candidate.falsePositiveCount == 1)
        #expect(first.candidate.intentionalTrialCount == 3)
        #expect(first.candidate.negativeControlCount == 3)
    }

    @Test("A threshold that misses deliberate movement cannot qualify")
    func missedIntentionalMovement() {
        let thresholds = GestureRecognitionThresholds(
            horizontalActivationDistance: 0.025,
            verticalActivationDistance: 0.020
        )
        let summary = GestureCalibrationReplay.evaluate(
            measurements: GestureCalibrationFixtures.completeMeasurements(),
            thresholds: thresholds
        )

        #expect(!summary.isQualified)
        #expect(summary.acceptedIntentionalTrialCount < summary.intentionalTrialCount)
        #expect(summary.rejectedIntentionalTrialCount > 0)
    }

    @Test("A permissive axis threshold exposes diagonal false positives")
    func diagonalFalsePositive() {
        let diagonal = GestureCalibrationFixtures.measurement(
            kind: .diagonalRejection,
            direction: .diagonalUpRight,
            frames: GestureCalibrationFixtures.diagonalFrames(x: 0.030, y: 0.025)
        )
        let thresholds = GestureRecognitionThresholds(
            horizontalActivationDistance: 0.006,
            axisDominanceRatio: 1.15
        )
        let summary = GestureCalibrationReplay.evaluate(
            measurements: [diagonal],
            thresholds: thresholds
        )

        #expect(!summary.isQualified)
        #expect(summary.falsePositiveCount == 1)
    }

    @Test("Replay event storage remains bounded under high-frequency movement")
    func boundedEvents() {
        let points = (0..<GestureCalibrationMeasurement.maximumFrameCount).map { index in
            (
                Double(index) * 0.01,
                index == GestureCalibrationMeasurement.maximumFrameCount - 1 ? 0 : 4,
                0.5,
                0.5 + Double(index) * 0.002
            )
        }
        let measurement = GestureCalibrationFixtures.measurement(
            kind: .verticalSweep,
            direction: .up,
            frames: GestureCalibrationFixtures.frames(from: points),
            synthesizeEvents: false
        )
        let summary = GestureCalibrationReplay.evaluate(
            measurements: [measurement],
            thresholds: .productionDefault
        )

        #expect(summary.eventOverflowCount == 1)
        #expect(!summary.isQualified)
    }

    @Test("Staggered release preserves an otherwise valid gesture")
    func staggeredRelease() {
        var frames = GestureCalibrationFixtures.verticalFrames()
        let release = frames.removeLast()
        frames.append(
            CalibrationFrameMetric(
                elapsed: 0.18,
                contactCount: 3,
                centroidX: 0.5,
                centroidY: 0.53,
                centroidDeltaX: 0,
                centroidDeltaY: 0,
                maximumContactDisplacement: 0.03,
                contactSpread: 0.08
            )
        )
        frames.append(release)
        let measurement = GestureCalibrationFixtures.measurement(
            kind: .verticalSweep,
            direction: .up,
            frames: frames
        )

        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .accepted(measurement))
    }

    @Test("Duplicate terminal events and cross-axis lifecycles are rejected")
    func invalidEventLifecycle() throws {
        let source = GestureCalibrationFixtures.completeMeasurements().first {
            $0.trial.kind == .verticalSweep
        }!
        let duplicateEnd = try GestureCalibrationMeasurement(
            trial: source.trial,
            frames: source.frames,
            observedEvents: source.observedEvents
                + [.init(elapsed: 0.20, event: .verticalEnded)]
        )
        #expect(
            GestureCalibrationTrialEvaluator.evaluate(duplicateEnd)
                == .retry(.duplicateTerminalEvent)
        )

        let wrongAxis = try GestureCalibrationMeasurement(
            trial: source.trial,
            frames: source.frames,
            observedEvents: [
                .init(elapsed: 0.08, event: .horizontalBegan(translationX: 0.02, translationY: 0)),
                .init(elapsed: 0.20, event: .horizontalEnded(translationX: 0.02, translationY: 0)),
            ]
        )
        #expect(GestureCalibrationTrialEvaluator.evaluate(wrongAxis) == .retry(.wrongAxis))
    }
}
