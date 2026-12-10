import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Gesture recorder, derivation, and Test Lab")
struct GestureRecorderAndTestLabTests {
    @Test("Recorder accepts one released example and destruction is terminal")
    func recordingLifecycle() throws {
        var recorder = try GestureExampleRecorder(expectedFingerCount: 4)
        let active = feature(sequence: 1, elapsed: 0, contactCount: 4, translationX: 0)
        let release = feature(sequence: 2, elapsed: 0.2, contactCount: 0, translationX: 0.08)

        guard case let .recording(count, _) = recorder.append(active) else {
            Issue.record("Expected recording state")
            return
        }
        #expect(count == 1)
        guard case let .accepted(example) = recorder.append(release) else {
            Issue.record("Expected accepted example")
            return
        }
        #expect(example.samples.count == 2)
        #expect(example.fingerCount == 4)

        recorder.destroy()
        #expect(recorder.append(active) == .retry(.cancelled))
    }

    @Test("Recorder rejects bad count, sequence, duration, and frame overflow")
    func recordingLimits() throws {
        var wrongCount = try GestureExampleRecorder(expectedFingerCount: 4)
        #expect(
            wrongCount.append(feature(sequence: 1, elapsed: 0, contactCount: 3, fingerCount: 3))
                == .retry(.wrongFingerCount(expected: 4, actual: 3))
        )
        var regressed = try GestureExampleRecorder(expectedFingerCount: 4)
        _ = regressed.append(feature(sequence: 2, elapsed: 0, contactCount: 4))
        #expect(
            regressed.append(feature(sequence: 1, elapsed: 0.1, contactCount: 4))
                == .retry(.sequenceRegressed)
        )
        var overtime = try GestureExampleRecorder(expectedFingerCount: 4)
        #expect(
            overtime.append(feature(sequence: 1, elapsed: 8.01, contactCount: 4))
                == .retry(.durationExceeded)
        )

        var bounded = try GestureExampleRecorder(expectedFingerCount: 4)
        for index in 0..<GestureExampleRecorder.maximumFrameCount {
            _ = bounded.append(
                feature(
                    sequence: UInt64(index + 1),
                    elapsed: Double(index) / 60,
                    contactCount: 4
                )
            )
        }
        #expect(
            bounded.append(feature(sequence: 481, elapsed: 8, contactCount: 0))
                == .retry(.frameLimitExceeded)
        )
    }

    @Test("Three positive examples deterministically derive a bounded translation")
    func deterministicDerivation() throws {
        let examples = [example(x: 0.08), example(x: 0.1), example(x: 0.12)]
        let first = try GestureDefinitionDeriver.derive(
            displayName: "Move Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: examples
        )
        let second = try GestureDefinitionDeriver.derive(
            displayName: "Move Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: examples
        )

        #expect(first.definition.stages == second.definition.stages)
        #expect(!first.definition.isEnabled)
        #expect(first.definition.action == nil)
        #expect(first.definition.qualification.state == .draft)
        guard case let .translation(direction, distance, alignment) = first.definition.stages[0].primitive else {
            Issue.record("Expected a translation primitive")
            return
        }
        #expect(direction == .right)
        #expect((0.008...0.3).contains(distance))
        #expect((0.55...0.95).contains(alignment))
    }

    @Test("Derivation rejects insufficient, inconsistent, and wrong-direction examples")
    func derivationFailures() {
        #expect(throws: GestureDerivationError.insufficientExamples(required: 3)) {
            _ = try GestureDefinitionDeriver.derive(
                displayName: "Too few",
                intent: .translation(.right),
                fingerCount: 4,
                positiveExamples: [example(x: 0.1)]
            )
        }
        #expect(throws: GestureDerivationError.inconsistentFingerCount) {
            _ = try GestureDefinitionDeriver.derive(
                displayName: "Mixed",
                intent: .translation(.right),
                fingerCount: 4,
                positiveExamples: [example(x: 0.1), example(x: 0.11), example(x: 0.12, fingerCount: 5)]
            )
        }
        #expect(throws: GestureDerivationError.exampleDoesNotMatchIntent(index: 0)) {
            _ = try GestureDefinitionDeriver.derive(
                displayName: "Wrong way",
                intent: .translation(.right),
                fingerCount: 4,
                positiveExamples: [example(x: -0.1), example(x: -0.11), example(x: -0.12)]
            )
        }
    }

    @Test("Intent evaluator returns typed measurements for an invalid teaching example")
    func typedIntentEvaluation() {
        let evaluation = GestureExampleIntentEvaluator.evaluate(
            example(x: -0.1),
            intent: .translation(.right),
            expectedFingerCount: 4
        )

        #expect(!evaluation.isAccepted)
        guard case let .directionMismatch(direction, alignment) = evaluation.issue else {
            Issue.record("Expected a direction mismatch")
            return
        }
        #expect(direction == .right)
        #expect(alignment < 0)
        #expect(evaluation.metrics.translation.x < 0)
        #expect(evaluation.metrics.frameCount >= 2)
    }

    @Test("Exclusive derivation requires and proves one initial surface zone")
    func exclusiveDerivationRequiresZone() throws {
        let examples = [example(x: 0.08), example(x: 0.1), example(x: 0.12)]
        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Reserved Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: examples,
            coexistence: .earlyReservation,
            initialZone: .center
        )

        #expect(derived.definition.coexistence == .earlyReservation)
        #expect(derived.definition.stages.first?.initialZone == .center)
        #expect(derived.compiledGesture.initialZone == .center)
        #expect(throws: GestureDerivationError.earlyReservationRequiresInitialZone) {
            _ = try GestureDefinitionDeriver.derive(
                displayName: "Unsafe",
                intent: .translation(.right),
                fingerCount: 4,
                positiveExamples: examples,
                coexistence: .earlyReservation
            )
        }
        #expect(
            throws: GestureDerivationError.initialZoneMismatch(
                index: 0,
                expected: .upperLeft
            )
        ) {
            _ = try GestureDefinitionDeriver.derive(
                displayName: "Wrong zone",
                intent: .translation(.right),
                fingerCount: 4,
                positiveExamples: examples,
                coexistence: .earlyReservation,
                initialZone: .upperLeft
            )
        }
    }

    @Test("Release-order examples derive and qualify one deterministic sequence")
    func contactSequenceDerivation() throws {
        let positives = (0..<3).map { _ in releaseSequenceExample([1, 3, 2, 4]) }
        let negatives = (0..<3).map { _ in releaseSequenceExample([4, 2, 3, 1]) }
        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Sequential Lift",
            intent: .contactSequence,
            fingerCount: 4,
            positiveExamples: positives
        )

        guard case let .contactSequence(releaseOrder) = derived.definition.stages[0].primitive else {
            Issue.record("Expected contact release sequence")
            return
        }
        #expect(releaseOrder == [1, 3, 2, 4])
        let report = GestureTestLabEvaluator.evaluate(
            candidate: derived.compiledGesture,
            positiveExamples: positives,
            negativeExamples: negatives
        )
        #expect(report.outcome == .passed)

        #expect(throws: GestureDerivationError.inconsistentContactSequence) {
            _ = try GestureDefinitionDeriver.derive(
                displayName: "Inconsistent",
                intent: .contactSequence,
                fingerCount: 4,
                positiveExamples: [positives[0], positives[1], negatives[0]]
            )
        }
    }

    @Test("Physical-click examples derive and reject tap-only controls")
    func physicalClickDerivation() throws {
        let positives = (0..<3).map { _ in physicalClickExample(includesClick: true) }
        let negatives = (0..<3).map { _ in physicalClickExample(includesClick: false) }
        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Four-Finger Click",
            intent: .physicalClick,
            fingerCount: 4,
            positiveExamples: positives
        )

        guard case .physicalClick = derived.definition.stages[0].primitive else {
            Issue.record("Expected a physical-click primitive")
            return
        }
        let report = GestureTestLabEvaluator.evaluate(
            candidate: derived.compiledGesture,
            positiveExamples: positives,
            negativeExamples: negatives
        )
        #expect(report.outcome == .passed)
        #expect(throws: GestureDerivationError.exampleDoesNotMatchIntent(index: 0)) {
            _ = try GestureDefinitionDeriver.derive(
                displayName: "Tap Only",
                intent: .physicalClick,
                fingerCount: 4,
                positiveExamples: negatives
            )
        }
    }

    @Test("Test Lab qualifies positive examples with optional safety checks")
    func qualificationPasses() throws {
        let positives = [example(x: 0.08), example(x: 0.1), example(x: 0.12)]
        let negatives = [example(x: -0.08), example(x: -0.1), example(x: -0.12)]
        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Move Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: positives
        )

        let report = GestureTestLabEvaluator.evaluate(
            candidate: derived.compiledGesture,
            positiveExamples: positives,
            negativeExamples: negatives
        )

        #expect(report.outcome == .passed)
        #expect(report.attempts.count == 6)
        #expect(report.attempts.allSatisfy { $0.passed })
        #expect(report.qualification?.state == .qualified)
        #expect(report.qualification?.testedSampleCount == 6)
        #expect(report.qualification?.verificationLevel == .safetyTested)
    }

    @Test("Test Lab permits positive-only qualification without negative teaching")
    func positiveOnlyQualification() throws {
        let positives = [example(x: 0.08), example(x: 0.1), example(x: 0.12)]
        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Move Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: positives
        )

        let report = GestureTestLabEvaluator.evaluate(
            candidate: derived.compiledGesture,
            positiveExamples: positives,
            negativeExamples: []
        )

        #expect(report.outcome == .passed)
        #expect(report.qualification?.testedSampleCount == 3)
        #expect(report.qualification?.verificationLevel == .positiveExamplesOnly)
    }

    @Test("Test Lab reports more samples, false matches, ambiguity, and static conflict")
    func qualificationFailures() throws {
        let positives = [example(x: 0.08), example(x: 0.1), example(x: 0.12)]
        let negatives = [example(x: -0.08), example(x: -0.1), example(x: -0.12)]
        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Move Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: positives
        )
        let needsMore = GestureTestLabEvaluator.evaluate(
            candidate: derived.compiledGesture,
            positiveExamples: [positives[0]],
            negativeExamples: [negatives[0]]
        )
        let falseMatch = GestureTestLabEvaluator.evaluate(
            candidate: derived.compiledGesture,
            positiveExamples: positives,
            negativeExamples: positives
        )
        let competitor = try CompiledGesture(
            displayName: "Same",
            fingerCountRange: 4...4,
            primitive: derived.compiledGesture.primitive
        )
        let ambiguous = GestureTestLabEvaluator.evaluate(
            candidate: derived.compiledGesture,
            positiveExamples: positives,
            negativeExamples: negatives,
            competingGestures: [competitor]
        )
        let conflict = GestureTestLabEvaluator.evaluate(
            candidate: derived.compiledGesture,
            positiveExamples: positives,
            negativeExamples: negatives,
            conflictReport: GestureConflictReport(
                conflicts: [
                    GestureConflict(
                        severity: .blocked,
                        otherGestureID: nil,
                        title: "Reserved",
                        explanation: "Reserved for a fixed gesture.",
                        suggestion: "Choose another direction."
                    )
                ]
            )
        )

        #expect(needsMore.outcome == .needsMoreExamples(positive: 1, negative: 1))
        #expect(falseMatch.outcome == .failed)
        #expect(ambiguous.outcome == .ambiguous)
        #expect(conflict.outcome == .conflict)
        #expect(conflict.attempts.count == 6)
    }

    @Test("Bounded recording and replay remain inside the off-callback budget")
    func performanceBudgetRecordingReplay() throws {
        let longExample = example(x: 0.2, frameCount: 480)
        let candidate = try GestureDefinitionDeriver.derive(
            displayName: "Fast Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: [
                longExample,
                example(x: 0.21, frameCount: 480),
                example(x: 0.22, frameCount: 480),
            ]
        ).compiledGesture
        let start = ContinuousClock.now
        var last: GestureTestLabReport?
        for _ in 0..<100 {
            last = GestureTestLabEvaluator.evaluate(
                candidate: candidate,
                positiveExamples: [longExample, longExample, longExample],
                negativeExamples: [example(x: -0.2), example(x: -0.21), example(x: -0.22)]
            )
        }
        let elapsed = start.duration(to: .now)

        #expect(last?.outcome == .passed)
        #expect(elapsed < wallClockBudget(.seconds(1)))
    }

    private func example(
        x: Double,
        fingerCount: Int = 4,
        frameCount: Int = 3
    ) -> GestureRecordingExample {
        let boundedCount = max(frameCount, 3)
        var samples: [GestureRecordedFeature] = []
        samples.reserveCapacity(boundedCount)
        for index in 0..<(boundedCount - 1) {
            let progress = Double(index) / Double(max(boundedCount - 2, 1))
            samples.append(
                GestureRecordedFeature(
                    feature(
                        sequence: UInt64(index + 1),
                        elapsed: Double(index) / 60,
                        contactCount: fingerCount,
                        fingerCount: fingerCount,
                        translationX: x * progress
                    )
                )
            )
        }
        samples.append(
            GestureRecordedFeature(
                feature(
                    sequence: UInt64(boundedCount),
                    elapsed: Double(boundedCount - 1) / 60,
                    contactCount: 0,
                    fingerCount: fingerCount,
                    translationX: x
                )
            )
        )
        return GestureRecordingExample(fingerCount: fingerCount, samples: samples)
    }

    /// Lifts one contact per frame with a deliberate 150 ms pause, as a
    /// sequential lift requires; a simultaneous release is not a sequence.
    private func releaseSequenceExample(_ releaseOrder: [Int]) -> GestureRecordingExample {
        let fingerCount = releaseOrder.count
        var samples = [
            GestureRecordedFeature(
                feature(sequence: 1, elapsed: 0, contactCount: fingerCount, fingerCount: fingerCount)
            )
        ]
        for liftCount in 1...fingerCount {
            samples.append(
                GestureRecordedFeature(
                    feature(
                        sequence: UInt64(liftCount + 1),
                        elapsed: 0.25 + Double(liftCount - 1) * 0.15,
                        contactCount: fingerCount - liftCount,
                        fingerCount: fingerCount,
                        releaseOrder: Array(releaseOrder.prefix(liftCount))
                    )
                )
            )
        }
        return GestureRecordingExample(fingerCount: fingerCount, samples: samples)
    }

    private func physicalClickExample(includesClick: Bool) -> GestureRecordingExample {
        var samples = [
            GestureRecordedFeature(
                feature(sequence: 1, elapsed: 0, contactCount: 4)
            )
        ]
        if includesClick {
            samples.append(
                GestureRecordedFeature(
                    feature(
                        sequence: 2,
                        elapsed: 0.05,
                        contactCount: 4,
                        physicalClickPhase: .down
                    )
                )
            )
            samples.append(
                GestureRecordedFeature(
                    feature(
                        sequence: 3,
                        elapsed: 0.08,
                        contactCount: 4,
                        physicalClickPhase: .up
                    )
                )
            )
        }
        samples.append(
            GestureRecordedFeature(
                feature(
                    sequence: includesClick ? 4 : 2,
                    elapsed: 0.1,
                    contactCount: 0
                )
            )
        )
        return GestureRecordingExample(fingerCount: 4, samples: samples)
    }

    private func feature(
        sequence: UInt64,
        elapsed: TimeInterval,
        contactCount: Int,
        fingerCount: Int = 4,
        translationX: Double = 0,
        releaseOrder: [Int]? = nil,
        physicalClickPhase: GesturePhysicalClickPhase = .none
    ) -> GestureFeatureVector {
        let centroid = NormalizedPoint(x: 0.5 + translationX, y: 0.5)
        return GestureFeatureVector(
            sequence: sequence,
            elapsed: elapsed,
            contactCount: contactCount,
            identityStayedStable: true,
            centroid: centroid,
            translation: NormalizedVector(x: translationX, y: 0),
            centroidDelta: NormalizedVector(x: translationX, y: 0),
            centroidVelocity: .zero,
            maximumContactMovement: abs(translationX),
            spread: contactCount == 0 ? 0 : 1,
            scale: 1,
            rotationRadians: 0,
            bounds: NormalizedBounds(minimum: centroid, maximum: centroid),
            principalAxis: abs(translationX) > 0.002 ? .horizontal : .stationary,
            initialZone: .center,
            currentZone: .center,
            placementOrder: Array(1...fingerCount),
            releaseOrder: releaseOrder ?? (contactCount == 0 ? Array(1...fingerCount) : []),
            stationaryDuration: translationX == 0 ? elapsed : 0,
            physicalClickPhase: physicalClickPhase
        )
    }
}
