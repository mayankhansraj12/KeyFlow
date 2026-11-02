import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Calibration analyzer regressions")
struct CalibrationAnalyzerRegressionTests {
    private typealias Trace = CalibrationTraceBuilder
    private let defaults = GestureRecognitionThresholds.productionDefault

    @Test("Staggered landing jumps never reach the noise floor (CA-2)")
    func landingJumpsAreExcludedFromNoise() throws {
        let neutral = Trace.measurement(kind: .neutralContacts, rest: 0.6, release: false, maximumDuration: 2)
        let stillness = Trace.measurement(kind: .stillnessRejection, rest: 0.7, maximumDuration: 3)
        let landingJump = neutral.expectedContactFrames.map { max(abs($0.centroidDeltaX), abs($0.centroidDeltaY)) }
            .max()

        // The fixture lands fingers 15 ms apart, so the first full frame jumps.
        #expect(try #require(landingJump) > 0.01)
        let noise = try #require(GestureCalibrationThresholdDerivation.noise(from: [neutral, stillness]))
        #expect(noise.floor < GestureRecognitionThresholds.Limits.verticalDeltaNoiseFloor.lowerBound)

        let plan = [neutral, stillness] + verticalSweeps(count: 2)
        guard case let .ready(candidate) = analyze(plan) else {
            Issue.record("Expected a quiet plan with vertical sweeps to qualify")
            return
        }
        #expect(candidate.thresholds.verticalDeltaNoiseFloor < defaults.verticalDeltaNoiseFloor)
        #expect(
            candidate.thresholds.verticalDeltaNoiseFloor
                == GestureRecognitionThresholds.Limits.verticalDeltaNoiseFloor.lowerBound)
    }

    @Test("A quiet trackpad with enough sweeps calibrates to a more responsive profile (CA-3)")
    func quietTrackpadIsMoreResponsive() throws {
        let result = analyze(quietPlan())

        guard case let .ready(candidate) = result else {
            Issue.record("Expected the quiet plan to qualify, got \(result)")
            return
        }
        #expect(candidate.thresholds.verticalActivationDistance < defaults.verticalActivationDistance)
        #expect(candidate.thresholds.horizontalActivationDistance < defaults.horizontalActivationDistance)
        #expect(candidate.thresholds.axisDominanceRatio < defaults.axisDominanceRatio)
        #expect(candidate.responsiveness == .moreResponsive)
        #expect(candidate.quality == .good)
        let candidateLatency = try #require(candidate.comparison.candidate.medianCommitLatency)
        let defaultLatency = try #require(candidate.comparison.productionDefault.medianCommitLatency)
        #expect(candidateLatency < defaultLatency)
        #expect(candidate.comparison.candidate.falsePositiveCount == 0)
        #expect(candidate.comparison.candidate.isQualified)
    }

    @Test("Fewer than four sweeps keep default activation and dominance (CA-3)")
    func tooFewSweepsKeepDefaults() {
        // Quick calibration before CA-3 recorded only one up and one down sweep.
        var plan = quietPlan().filter { $0.trial.kind != .verticalSweep && $0.trial.kind != .horizontalSweep }
        plan += verticalSweeps(count: 2)

        let thresholds = GestureCalibrationThresholdDerivation.derive(from: plan)

        #expect(thresholds.verticalActivationDistance == defaults.verticalActivationDistance)
        #expect(thresholds.horizontalActivationDistance == defaults.horizontalActivationDistance)
        #expect(thresholds.axisDominanceRatio == defaults.axisDominanceRatio)
    }

    @Test("A later commit without a reliability gain falls back to default activation (CA-3)")
    func deliberateActivationNeedsEvidence() throws {
        // Taps wobble 0.005 vertically: below the default boundary, so defaults
        // already recognize them, but enough to push a derived boundary higher.
        var plan = quietPlan().filter { $0.trial.kind != .tap }
        plan += (3...5).map { tap(fingerCount: $0, drift: .init(dx: 0, dy: 0.005, duration: 0.05)) }

        #expect(
            GestureCalibrationThresholdDerivation.derive(from: plan).verticalActivationDistance
                > defaults.verticalActivationDistance)
        guard case let .ready(candidate) = analyze(plan) else {
            Issue.record("Expected the stream and tap groups to qualify")
            return
        }
        #expect(candidate.thresholds.verticalActivationDistance == defaults.verticalActivationDistance)
        #expect(candidate.comparison.responseIsNoWorse)
    }

    @Test("A stillness false positive justifies a more deliberate boundary (CA-3)")
    func stillnessFalsePositiveRaisesActivation() throws {
        var plan = quietPlan().filter { $0.trial.kind != .stillnessRejection }
        plan.append(
            Trace.measurement(
                kind: .stillnessRejection,
                rest: 0.2,
                drift: .init(dx: 0, dy: 0.008, duration: 0.45),
                maximumDuration: 3
            )
        )

        guard case let .ready(candidate) = analyze(plan) else {
            Issue.record("Expected the candidate to remove the stillness reaction")
            return
        }
        #expect(candidate.thresholds.verticalActivationDistance > defaults.verticalActivationDistance)
        #expect(candidate.comparison.productionDefault.falsePositiveCount == 1)
        #expect(candidate.comparison.candidate.falsePositiveCount == 0)
        #expect(candidate.quality == .good)
        #expect(candidate.responsiveness != .moreResponsive)
    }

    @Test("Zero intentional trials recommend exact production defaults (CA-4)")
    func noIntentionalTrialsRecommendDefaults() {
        let plan = [
            Trace.measurement(kind: .neutralContacts, rest: 0.6, release: false, maximumDuration: 2),
            Trace.measurement(kind: .stillnessRejection, rest: 0.7, maximumDuration: 3),
        ]

        guard case let .ready(candidate) = analyze(plan) else {
            Issue.record("Expected a defaults recommendation")
            return
        }
        #expect(candidate.thresholds == .productionDefault)
        #expect(candidate.quality == .defaultRecommended)
        #expect(candidate.responsiveness == .productionDefaults)
    }

    @Test("Only measured fields move away from production defaults (CA-4)")
    func unmeasuredFieldsKeepDefaults() {
        // Slow but recognized taps loosen only the tap duration.
        let plan = [
            Trace.measurement(kind: .neutralContacts, rest: 0.6, release: false, maximumDuration: 2),
            tap(fingerCount: 4, rest: 0.42),
            tap(fingerCount: 4, rest: 0.40),
            Trace.measurement(kind: .stillnessRejection, rest: 0.7, maximumDuration: 3),
        ]

        let thresholds = GestureCalibrationThresholdDerivation.derive(from: plan)

        #expect(thresholds.tapMaximumDuration > defaults.tapMaximumDuration)
        #expect(thresholds.tapMaximumMovement == defaults.tapMaximumMovement)
        #expect(thresholds.verticalActivationDistance == defaults.verticalActivationDistance)
        #expect(thresholds.horizontalActivationDistance == defaults.horizontalActivationDistance)
        #expect(thresholds.axisDominanceRatio == defaults.axisDominanceRatio)
        #expect(thresholds.verticalDeltaNoiseFloor == defaults.verticalDeltaNoiseFloor)
        #expect(thresholds.horizontalUpdateDistance == defaults.horizontalUpdateDistance)
    }

    /// The plan itself defines which kinds are required, as in the app.
    private func analyze(_ plan: [GestureCalibrationMeasurement]) -> GestureCalibrationAnalysisResult {
        GestureCalibrationAnalyzer.analyze(measurements: plan, requirements: .init(minimumAcceptedAttempts: [:]))
    }

    private func quietPlan() -> [GestureCalibrationMeasurement] {
        [Trace.measurement(kind: .neutralContacts, rest: 0.6, release: false, maximumDuration: 2)]
            + (3...5).map { tap(fingerCount: $0) }
            + verticalSweeps(count: 4)
            + horizontalSweeps(count: 4)
            + [
                Trace.measurement(
                    kind: .diagonalRejection,
                    direction: .diagonalUpRight,
                    rest: 0.05,
                    motion: .init(dx: 0.04, dy: 0.04, duration: 0.3)
                ),
                Trace.measurement(
                    kind: .diagonalRejection,
                    direction: .diagonalDownLeft,
                    rest: 0.05,
                    motion: .init(dx: -0.04, dy: -0.04, duration: 0.3)
                ),
                Trace.measurement(kind: .stillnessRejection, rest: 0.7, maximumDuration: 3),
            ]
    }

    private func tap(
        fingerCount: Int,
        rest: TimeInterval = 0.05,
        drift: CalibrationTraceBuilder.Motion = .init(dx: 0.000_5, dy: 0.000_8, duration: 0.05)
    ) -> GestureCalibrationMeasurement {
        Trace.measurement(kind: .tap, fingerCount: fingerCount, rest: rest, drift: drift)
    }

    private func verticalSweeps(count: Int) -> [GestureCalibrationMeasurement] {
        (0..<count).map { index in
            let up = index.isMultiple(of: 2)
            return Trace.measurement(
                kind: .verticalSweep,
                direction: up ? .up : .down,
                rest: 0.05,
                motion: .init(dx: 0, dy: up ? 0.066 : -0.066, duration: 0.5)
            )
        }
    }

    private func horizontalSweeps(count: Int) -> [GestureCalibrationMeasurement] {
        (0..<count).map { index in
            let right = index.isMultiple(of: 2)
            return Trace.measurement(
                kind: .horizontalSweep,
                direction: right ? .right : .left,
                rest: 0.05,
                motion: .init(dx: right ? 0.09 : -0.09, dy: 0, duration: 0.45)
            )
        }
    }
}
