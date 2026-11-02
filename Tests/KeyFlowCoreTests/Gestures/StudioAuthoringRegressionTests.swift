import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Gesture Studio authoring regressions")
struct StudioAuthoringRegressionTests {
    // MARK: Intent inference and derivation (ST-5)

    @Test("A natural staggered tap release is learned as a tap, not a sequential lift")
    func naturalTapReleaseIsTap() throws {
        let example = recording(
            stationaryFrames: 8,
            liftGap: 0.017,
            releaseOrder: [2, 1, 4, 3],
            partialTranslationX: 0.04
        )

        let result = try GestureIntentInferrer.infer(example, expectedFingerCount: 4)

        #expect(result.intent == .tap)
        #expect(!result.evidence.observedSequentialLift)
        #expect(result.evidence.translation.magnitude < 0.01)
    }

    @Test("A natural staggered hold release is learned as a hold")
    func naturalHoldReleaseIsHold() throws {
        let example = recording(
            stationaryFrames: 40,
            liftGap: 0.03,
            releaseOrder: [3, 4, 1, 2],
            partialTranslationX: 0.03
        )

        let result = try GestureIntentInferrer.infer(example, expectedFingerCount: 4)

        #expect(result.intent == .hold)
    }

    @Test("Deliberately separated lifts are learned as a sequential lift")
    func separatedLiftsAreSequence() throws {
        let example = recording(stationaryFrames: 8, liftGap: 0.18, releaseOrder: [1, 3, 2, 4])

        let result = try GestureIntentInferrer.infer(example, expectedFingerCount: 4)

        #expect(result.intent == .contactSequence)
        #expect(result.evidence.observedSequentialLift)
    }

    @Test("Translation thresholds come from the last frame with every finger down")
    func translationUsesFullContactSample() throws {
        let examples = (0..<3).map { _ in
            recording(
                stationaryFrames: 0,
                swipeX: 0.1,
                liftGap: 0.02,
                releaseOrder: [1, 2, 3, 4],
                partialTranslationX: 0.25
            )
        }

        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Swipe Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: examples
        )

        guard case let .translation(direction, distance, _) = derived.definition.stages[0].primitive else {
            Issue.record("Expected a translation")
            return
        }
        #expect(direction == .right)
        #expect(abs(distance - 0.07) < 0.000_1)
    }

    // MARK: Sequential lift evaluation and conflicts (ST-3)

    @Test("A simultaneous release is not accepted as a sequential lift")
    func simultaneousReleaseIsNotSequence() throws {
        let simultaneous = recording(stationaryFrames: 8, liftGap: 0, releaseOrder: [1, 2, 3, 4])
        let staggered = recording(stationaryFrames: 8, liftGap: 0.15, releaseOrder: [1, 2, 3, 4])

        let rejected = GestureExampleIntentEvaluator.evaluate(
            simultaneous,
            intent: .contactSequence,
            expectedFingerCount: 4
        )
        let accepted = GestureExampleIntentEvaluator.evaluate(
            staggered,
            intent: .contactSequence,
            expectedFingerCount: 4
        )

        guard case let .liftsNotSeparated(minimumGap, actual) = rejected.issue else {
            Issue.record("Expected separated lifts to be required")
            return
        }
        #expect(minimumGap == GestureContactLiftTiming.minimumSequentialLiftGap)
        #expect(actual == 0)
        #expect(accepted.isAccepted)
        #expect(throws: GestureDerivationError.exampleDoesNotMatchIntent(index: 0)) {
            _ = try GestureDefinitionDeriver.derive(
                displayName: "Lift",
                intent: .contactSequence,
                fingerCount: 4,
                positiveExamples: [simultaneous, simultaneous, simultaneous]
            )
        }
    }

    @Test("A sequential lift conflicts with a fixed tap and warns against a custom tap")
    func sequenceOverlapsTaps() throws {
        let sequence = try compiled("Lift", .contactSequence(releaseOrder: [1, 2, 3, 4], maximumDuration: 2))
        let tap = try compiled("Tap", .tap(maximumDuration: 0.5, maximumMovement: 0.03))

        let fixed = GestureConflictAnalyzer.analyze(
            sequence,
            customGestures: [],
            reservations: [GestureReservation(owner: .keyFlowFixed("Mute / Unmute"), fingerCount: 4, family: .tap)]
        )
        let custom = GestureConflictAnalyzer.analyze(sequence, customGestures: [tap], reservations: [])

        #expect(fixed.outcome == .blocked)
        #expect(custom.outcome == .allowedWithWarning)
        #expect(custom.conflicts.first?.title == "Possible interaction")
    }

    // MARK: Stage sequences (ST-7)

    @Test("A sequence is only a possible interaction with its own first stage")
    func prefixIsPossibleInteraction() throws {
        let hold = CompiledGesturePrimitive.hold(minimumDuration: 0.3, maximumMovement: 0.03, maximumDuration: 2)
        let source = try compiled("Hold", hold)
        let sequence = try compiled("Hold Then Right", stages: [hold, translation(.right)])
        let same = try compiled("Same Sequence", stages: [hold, translation(.right)])
        let otherWay = try compiled("Hold Then Left", stages: [hold, translation(.left)])

        let prefix = GestureConflictAnalyzer.analyze(sequence, customGestures: [source], reservations: [])
        let identical = GestureConflictAnalyzer.analyze(sequence, customGestures: [same], reservations: [])
        let divergent = GestureConflictAnalyzer.analyze(sequence, customGestures: [otherWay], reservations: [])

        #expect(prefix.outcome == .allowedWithWarning)
        #expect(prefix.conflicts.first?.title == "Possible interaction")
        #expect(identical.outcome == .blocked)
        #expect(identical.conflicts.first?.title == "Indistinguishable gesture")
        #expect(divergent.conflicts.isEmpty)
    }

    @Test("Every stage of a sequence is checked against fixed reservations")
    func laterStageReservation() throws {
        let hold = CompiledGesturePrimitive.hold(minimumDuration: 0.3, maximumMovement: 0.03, maximumDuration: 2)
        let sequence = try compiled("Hold Then Right", stages: [hold, translation(.right)])

        let report = GestureConflictAnalyzer.analyze(
            sequence,
            customGestures: [],
            reservations: [
                GestureReservation(
                    owner: .keyFlowFixed("Window Switcher"), fingerCount: 4, family: .horizontalTranslation)
            ]
        )

        #expect(report.outcome == .blocked)
    }

    // MARK: Reservation direction cones (ST-9)

    @Test("Diagonal swipes whose cone reaches an axis overlap built-in swipes")
    func alignmentAwareReservations() throws {
        let switcher = GestureReservation(
            owner: .keyFlowFixed("Window Switcher"),
            fingerCount: 4,
            family: .horizontalTranslation
        )
        let volume = GestureReservation(
            owner: .keyFlowFixed("Volume Adjustment"),
            fingerCount: 4,
            family: .verticalTranslation
        )
        let diagonal = try compiled("Upper Right", translation(.upperRight, alignment: 0.82))
        let strictUp = try compiled("Up", translation(.up, alignment: 0.95))

        #expect(
            GestureConflictAnalyzer.analyze(diagonal, customGestures: [], reservations: [switcher]).outcome == .blocked)
        #expect(
            GestureConflictAnalyzer.analyze(diagonal, customGestures: [], reservations: [volume]).outcome == .blocked)
        #expect(
            GestureConflictAnalyzer.analyze(strictUp, customGestures: [], reservations: [switcher]).conflicts.isEmpty)
        #expect(
            GestureConflictAnalyzer.analyze(strictUp, customGestures: [], reservations: [volume]).outcome == .blocked)
    }

    // MARK: Tap and hold (ST-16)

    @Test("A tap and a hold overlap whenever the hold commits before the tap expires")
    func tapHoldOverlap() throws {
        let tap = try compiled("Tap", .tap(maximumDuration: 0.5, maximumMovement: 0.02))
        let looseHold = try compiled(
            "Loose Hold",
            .hold(minimumDuration: 0.3, maximumMovement: 0.05, maximumDuration: 2)
        )
        let longHold = try compiled(
            "Long Hold",
            .hold(minimumDuration: 0.8, maximumMovement: 0.01, maximumDuration: 2)
        )

        let overlapping = GestureConflictAnalyzer.analyze(tap, customGestures: [looseHold], reservations: [])
        let separate = GestureConflictAnalyzer.analyze(tap, customGestures: [longHold], reservations: [])

        #expect(overlapping.outcome == .needsChange)
        #expect(separate.conflicts.isEmpty)
    }

    // MARK: Replay evaluation (ST-2, ST-19)

    @Test("Replay starts arbitration once a staggered landing reaches every finger")
    func replayWaitsForFullLanding() throws {
        let candidate = try compiled("Swipe Right", translation(.right, distance: 0.04))
        var samples: [GestureRecordedFeature] = []
        for landed in 1...3 {
            samples.append(
                sample(sequence: UInt64(landed), elapsed: Double(landed) * 0.03, contacts: landed, placed: landed)
            )
        }
        for index in 0..<6 {
            samples.append(
                sample(
                    sequence: UInt64(index + 4),
                    elapsed: Double(index) / 60,
                    contacts: 4,
                    placed: 4,
                    translationX: Double(index) * 0.02
                )
            )
        }
        samples.append(sample(sequence: 10, elapsed: 0.15, contacts: 0, placed: 4, translationX: 0.1))
        let example = GestureRecordingExample(fingerCount: 4, samples: samples)

        let attempt = GestureTestLabEvaluator.evaluateAttempt(example, expectation: .shouldMatch, candidate: candidate)

        #expect(attempt.wasEvaluated)
        #expect(attempt.didMatch)
        #expect(attempt.passed)
    }

    @Test("A negative example that cannot be replayed fails instead of passing")
    func unevaluableNegativeFails() throws {
        let candidate = try compiled("Swipe Right", translation(.right, distance: 0.04))
        let empty = GestureRecordingExample(fingerCount: 4, samples: [])
        let positives = (0..<3).map { _ in
            recording(stationaryFrames: 0, swipeX: 0.1, liftGap: 0.02, releaseOrder: [1, 2, 3, 4])
        }

        let attempt = GestureTestLabEvaluator.evaluateAttempt(empty, expectation: .shouldNotMatch, candidate: candidate)
        let report = GestureTestLabEvaluator.evaluate(
            candidate: candidate,
            positiveExamples: positives,
            negativeExamples: [empty]
        )

        #expect(!attempt.wasEvaluated)
        #expect(!attempt.passed)
        #expect(report.outcome == .failed)
        #expect(report.qualification == nil)
    }

    @Test("One safety check does not mark a gesture safety tested")
    func safetyTestedNeedsRecommendedChecks() throws {
        let candidate = try compiled("Swipe Right", translation(.right, distance: 0.04))
        let positives = (0..<3).map { _ in
            recording(stationaryFrames: 0, swipeX: 0.1, liftGap: 0.02, releaseOrder: [1, 2, 3, 4])
        }
        let negative = recording(stationaryFrames: 0, swipeX: -0.1, liftGap: 0.02, releaseOrder: [1, 2, 3, 4])

        let one = GestureTestLabEvaluator.evaluate(
            candidate: candidate, positiveExamples: positives, negativeExamples: [negative])
        let three = GestureTestLabEvaluator.evaluate(
            candidate: candidate,
            positiveExamples: positives,
            negativeExamples: [negative, negative, negative]
        )

        #expect(one.qualification?.verificationLevel == .positiveExamplesOnly)
        #expect(three.qualification?.verificationLevel == .safetyTested)
    }

    // MARK: Recorded features and compilation (ST-20, ST-21, ST-14)

    @Test("Recorded features keep spread and bounds for faithful replay")
    func recordedFeaturesKeepGeometry() {
        let bounds = NormalizedBounds(
            minimum: NormalizedPoint(x: 0.31, y: 0.42),
            maximum: NormalizedPoint(x: 0.58, y: 0.55)
        )
        let vector = feature(sequence: 1, elapsed: 0.1, contacts: 4, placed: 4, spread: 0.083, bounds: bounds)

        let replayed = GestureRecordedFeature(vector).featureVector

        #expect(replayed.spread == 0.083)
        #expect(replayed.bounds == bounds)
        #expect(replayed == vector)
    }

    @Test("Derivation and compilation share one stage mapping")
    func sharedStageMapping() throws {
        let examples = (0..<3).map { _ in
            recording(stationaryFrames: 0, swipeX: 0.1, liftGap: 0.02, releaseOrder: [1, 2, 3, 4])
        }
        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Swipe Right",
            intent: .translation(.right),
            fingerCount: 4,
            positiveExamples: examples
        )
        var definition = derived.definition
        definition.qualification = CustomGestureQualification(state: .qualified, testedSampleCount: 3)
        definition.action = .supported(ActionDefinition(kind: .playPause, value: ""))
        definition.isEnabled = true

        let compiledByRuntime = CustomGestureCompiler.compile([definition], generation: 1).snapshot.gestures.first

        #expect(compiledByRuntime?.stages == derived.compiledGesture.stages)
        #expect(
            definition.stages[0].compiledPrimitive.map(CompiledGestureStage.init(primitive:))
                == derived.compiledGesture.stages.first
        )
    }

    @Test("Recognition compiles for any activation without an action or qualification")
    func recognitionCompilesWithoutAction() {
        let continuous = CustomGestureDefinition(
            displayName: "Volume Slide",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(direction: .up, activationDistance: 0.04, minimumDirectionalAlignment: 0.8)
                )
            ],
            activation: .continuousOneAxis,
            qualification: .needsRetest
        )
        var unsupported = continuous
        unsupported.stages = [CustomGestureStage(primitive: .unsupported(kind: "future"))]

        #expect(CustomGestureCompiler.compileRecognition(of: continuous)?.id == continuous.id)
        #expect(CustomGestureCompiler.compile([continuous], generation: 1).compiledCount == 0)
        #expect(CustomGestureCompiler.compileRecognition(of: unsupported) == nil)
    }

    @Test("Only recognition settings decide whether an edit needs a retest")
    func recognitionIdentity() {
        let original = CustomGestureDefinition(
            displayName: "Tap",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: .tap(maximumMovement: 0.03))]
        )
        var renamed = original
        renamed.displayName = "Renamed Tap"
        renamed.action = .supported(ActionDefinition(kind: .toggleMute, value: ""))
        var fewerFingers = original
        fewerFingers.fingerRange = CustomGestureFingerRange(minimum: 3, maximum: 3)

        #expect(renamed.hasSameRecognition(as: original))
        #expect(!fewerFingers.hasSameRecognition(as: original))
    }

    // MARK: Fixtures

    /// Four fingers land together, stay down for `stationaryFrames` at 60 Hz
    /// while moving `swipeX`, then lift one by one `liftGap` apart, or all on
    /// one frame when `liftGap` is zero. Lift frames report
    /// `partialTranslationX`, as the remaining contacts do.
    private func recording(
        stationaryFrames: Int,
        swipeX: Double = 0,
        liftGap: TimeInterval,
        releaseOrder: [Int],
        partialTranslationX: Double? = nil
    ) -> GestureRecordingExample {
        let frameCount = max(stationaryFrames, 6)
        var samples: [GestureRecordedFeature] = []
        var stationary: TimeInterval = 0
        for index in 0..<frameCount {
            let progress = Double(index) / Double(frameCount - 1)
            let elapsed = Double(index) / 60
            stationary = swipeX == 0 ? elapsed : 0
            samples.append(
                sample(
                    sequence: UInt64(index + 1),
                    elapsed: elapsed,
                    contacts: 4,
                    placed: 4,
                    translationX: swipeX * progress,
                    movement: swipeX == 0 ? 0.004 : abs(swipeX * progress),
                    stationary: stationary
                )
            )
        }
        let lastFullElapsed = Double(frameCount - 1) / 60
        let lastTranslation = partialTranslationX ?? swipeX
        let liftCounts = liftGap == 0 ? [4] : Array(1...4)
        for lifted in liftCounts {
            let isRelease = lifted == 4
            samples.append(
                sample(
                    sequence: UInt64(frameCount + lifted),
                    elapsed: lastFullElapsed + 0.02 + Double(lifted - 1) * liftGap,
                    contacts: 4 - lifted,
                    placed: 4,
                    translationX: isRelease ? lastTranslation : (partialTranslationX ?? swipeX),
                    movement: swipeX == 0 ? 0.006 : abs(swipeX),
                    releaseOrder: Array(releaseOrder.prefix(lifted)),
                    stationary: 0
                )
            )
        }
        return GestureRecordingExample(fingerCount: 4, samples: samples)
    }

    private func sample(
        sequence: UInt64,
        elapsed: TimeInterval,
        contacts: Int,
        placed: Int,
        translationX: Double = 0,
        movement: Double? = nil,
        releaseOrder: [Int] = [],
        stationary: TimeInterval = 0
    ) -> GestureRecordedFeature {
        GestureRecordedFeature(
            feature(
                sequence: sequence,
                elapsed: elapsed,
                contacts: contacts,
                placed: placed,
                translationX: translationX,
                movement: movement ?? abs(translationX),
                releaseOrder: releaseOrder,
                stationary: stationary
            )
        )
    }

    private func feature(
        sequence: UInt64,
        elapsed: TimeInterval,
        contacts: Int,
        placed: Int,
        translationX: Double = 0,
        movement: Double = 0,
        releaseOrder: [Int] = [],
        stationary: TimeInterval = 0,
        spread: Double = 0.06,
        bounds: NormalizedBounds? = nil
    ) -> GestureFeatureVector {
        let centroid = NormalizedPoint(x: 0.45 + translationX, y: 0.5)
        return GestureFeatureVector(
            sequence: sequence,
            elapsed: elapsed,
            contactCount: contacts,
            identityStayedStable: true,
            centroid: centroid,
            translation: NormalizedVector(x: translationX, y: 0),
            centroidDelta: .zero,
            centroidVelocity: .zero,
            maximumContactMovement: movement,
            spread: contacts == 0 ? 0 : spread,
            scale: 1,
            rotationRadians: 0,
            bounds: bounds ?? NormalizedBounds(minimum: centroid, maximum: centroid),
            principalAxis: abs(translationX) > 0.002 ? .horizontal : .stationary,
            initialZone: .center,
            currentZone: .center,
            placementOrder: Array(1...max(placed, 1)),
            releaseOrder: releaseOrder,
            stationaryDuration: stationary
        )
    }

    private func translation(
        _ direction: GestureTranslationDirection,
        distance: Double = 0.05,
        alignment: Double = 0.82
    ) -> CompiledGesturePrimitive {
        .translation(
            direction: direction,
            activationDistance: distance,
            minimumDirectionalAlignment: alignment,
            maximumDuration: 2
        )
    }

    private func compiled(_ name: String, _ primitive: CompiledGesturePrimitive) throws -> CompiledGesture {
        try CompiledGesture(displayName: name, fingerCountRange: 4...4, primitive: primitive)
    }

    private func compiled(_ name: String, stages: [CompiledGesturePrimitive]) throws -> CompiledGesture {
        try CompiledGesture(
            displayName: name,
            fingerCountRange: 4...4,
            stages: stages.map(CompiledGestureStage.init(primitive:))
        )
    }
}
