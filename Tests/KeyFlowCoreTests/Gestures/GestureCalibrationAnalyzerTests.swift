import Testing

@testable import KeyFlowCore

@Suite("Gesture calibration analyzer")
struct GestureCalibrationAnalyzerTests {
    @Test("Robust statistics are deterministic and resist isolated outliers")
    func robustStatistics() {
        let values = [1.0, 1.0, 1.0, 1.1, 100.0]

        #expect(RobustStatistics.median(values) == 1.0)
        #expect(RobustStatistics.medianAbsoluteDeviation(values) == 0.0)
        #expect(RobustStatistics.percentile(values, probability: 0) == 1.0)
        #expect(RobustStatistics.percentile(values, probability: 1) == 100.0)
        #expect(RobustStatistics.percentile([], probability: 0.5) == nil)
    }

    @Test("Identical labelled measurements always produce the same bounded result")
    func deterministicAnalysis() {
        let measurements = GestureCalibrationFixtures.completeMeasurements()
        let first = GestureCalibrationAnalyzer.analyze(measurements: measurements)
        let second = GestureCalibrationAnalyzer.analyze(measurements: measurements)

        #expect(first == second)
        guard case let .ready(candidate) = first else {
            Issue.record("Expected the complete fixture set to qualify")
            return
        }
        #expect(candidate.acceptedTrialCount == measurements.count)
        #expect(candidate.comparison.candidate.isQualified)
        #expect(candidate.comparison.candidateIsNoWorse)
        #expect(
            GestureRecognitionThresholds.Limits.verticalDeltaNoiseFloor.contains(
                candidate.thresholds.verticalDeltaNoiseFloor
            )
        )
        #expect(
            GestureRecognitionThresholds.Limits.horizontalActivationDistance.contains(
                candidate.thresholds.horizontalActivationDistance
            )
        )
    }

    @Test("A missing required trial returns an exact retry reason")
    func missingTrial() {
        let measurements = GestureCalibrationFixtures.completeMeasurements().filter {
            $0.trial.kind != .physicalClick
        }

        let result = GestureCalibrationAnalyzer.analyze(measurements: measurements)
        #expect(
            result
                == .needsRetry(
                    .insufficientAcceptedTrials(
                        kind: .physicalClick,
                        minimum: 1,
                        actual: 0
                    )
                )
        )
    }

    @Test("Invalid identity and non-finite geometry fail before threshold derivation")
    func invalidInput() throws {
        let valid = GestureCalibrationFixtures.completeMeasurements()[0]
        let identityChanged = try GestureCalibrationMeasurement(
            trial: valid.trial,
            frames: valid.frames,
            identityStayedStable: false
        )
        #expect(
            GestureCalibrationAnalyzer.analyze(
                measurements: [identityChanged],
                requirements: GestureCalibrationRequirements(
                    minimumAcceptedAttempts: [.neutralContacts: 1]
                )
            ) == .needsRetry(.identityChanged)
        )

        let invalidFrames = [
            CalibrationFrameMetric(
                elapsed: 0,
                contactCount: 4,
                centroidX: .nan,
                centroidY: 0,
                centroidDeltaX: 0,
                centroidDeltaY: 0,
                maximumContactDisplacement: 0,
                contactSpread: 0.08
            )
        ]
        let invalidGeometry = try GestureCalibrationMeasurement(
            trial: valid.trial,
            frames: invalidFrames
        )
        #expect(
            GestureCalibrationAnalyzer.analyze(
                measurements: [invalidGeometry],
                requirements: GestureCalibrationRequirements(
                    minimumAcceptedAttempts: [.neutralContacts: 1]
                )
            ) == .needsRetry(.invalidGeometry)
        )
    }

    @Test("Trial buffers reject unbounded frames and events")
    func boundedMeasurement() throws {
        let trial = try GestureCalibrationTrial(
            kind: .tap,
            expectedFingerCount: 4
        )
        let frame = GestureCalibrationFixtures.tapFrames()[0]
        let tooManyFrames = Array(
            repeating: frame,
            count: GestureCalibrationMeasurement.maximumFrameCount + 1
        )
        #expect(throws: GestureCalibrationMeasurementError.tooManyFrames(481)) {
            try GestureCalibrationMeasurement(trial: trial, frames: tooManyFrames)
        }

        let event = GestureCalibrationObservedEvent(
            elapsed: 0,
            event: .discrete(.fourFingerTap)
        )
        let tooManyEvents = Array(
            repeating: event,
            count: GestureCalibrationMeasurement.maximumEventCount + 1
        )
        #expect(
            throws: GestureCalibrationMeasurementError.tooManyEvents(
                GestureCalibrationMeasurement.maximumEventCount + 1)
        ) {
            try GestureCalibrationMeasurement(
                trial: trial,
                frames: GestureCalibrationFixtures.tapFrames(),
                observedEvents: tooManyEvents
            )
        }
    }
}
