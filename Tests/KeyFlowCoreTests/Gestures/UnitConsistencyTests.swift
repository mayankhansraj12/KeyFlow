import Foundation
import Testing

@testable import KeyFlowCore

/// Authoring and runtime judge a gesture in the same units: direction in
/// physical proportions, swipe activation distance in normalized units, and
/// contact movement in physical units. A compound stage after a directional
/// stage also starts when the hand leaves a pause.
///
/// Recordings start once every finger is down, as Studio's recorder does, and
/// end with a staggered lift. Runtime tests also land fingers one at a time.
@Suite("Authoring and runtime unit consistency")
struct UnitConsistencyTests {
    private typealias Frame = (time: TimeInterval, contacts: [TouchSample])

    private let wide = 1.6

    // MARK: Direction during authoring

    @Test("Inference reads a swipe's direction in physical proportions")
    func inferredDirectionIsPhysical() throws {
        // 2:1 on the glass is 26.6° from horizontal, a rightward swipe. On a
        // 1.6:1 trackpad it is 1.25:1 in normalized coordinates.
        let normalized = (0.05 / wide, 0.025)
        let wideExample = try recordedExample(travel: normalized, aspectRatio: wide)
        let squareExample = try recordedExample(travel: normalized, aspectRatio: 1)

        let onWide = try GestureIntentInferrer.infer(wideExample, expectedFingerCount: 4)
        let onSquare = try GestureIntentInferrer.infer(squareExample, expectedFingerCount: 4)

        #expect(onWide.intent == .translation(.right))
        #expect(onSquare.intent == .translation(.upperRight))
        #expect(onWide.evidence.translation == onSquare.evidence.translation)
    }

    @Test("An example's direction is checked the way the runtime will judge it")
    func exampleAlignmentIsPhysical() throws {
        // 30° above horizontal on the glass is 60° away from up: outside the
        // 0.55 alignment that both the evaluator and this runtime swipe use.
        let normalized = (cos(Double.pi / 6) * 0.04 / wide, sin(Double.pi / 6) * 0.04)
        // The same normalized motion on a square surface is 43° from up.
        let wideExample = try recordedExample(travel: normalized, aspectRatio: wide)
        let squareExample = try recordedExample(travel: normalized, aspectRatio: 1)

        let onWide = GestureExampleIntentEvaluator.evaluate(
            wideExample,
            intent: .translation(.up),
            expectedFingerCount: 4
        )
        let onSquare = GestureExampleIntentEvaluator.evaluate(
            squareExample,
            intent: .translation(.up),
            expectedFingerCount: 4
        )
        var runtime = TranslationGestureRecognizer(
            fingerCount: 4,
            direction: .up,
            activationDistance: 0.02,
            minimumDirectionalAlignment: 0.55
        )
        let runtimeStatuses = try featureVectors(swipeFrames(travel: normalized), aspectRatio: wide)
            .map { runtime.update($0) }

        guard case let .directionMismatch(_, alignment) = onWide.issue else {
            Issue.record("Expected a direction mismatch, got \(String(describing: onWide.issue))")
            return
        }
        #expect(abs(alignment - 0.5) < 0.000_1)
        #expect(onSquare.isAccepted)
        #expect(runtimeStatuses.last?.failure == .directionMismatch)
    }

    // MARK: Conflict analysis units

    @Test("A sideways swipe needs more physical travel than a tap allows on a wide trackpad")
    func conflictComparesPhysicalTravel() throws {
        let tap = try compiled("Tap", .tap(maximumDuration: 0.5, maximumMovement: 0.035))
        let hold = try compiled("Hold", .hold(minimumDuration: 0.3, maximumMovement: 0.035, maximumDuration: 2))
        let right = try compiled("Right", swipe(.right, activation: 0.03))
        let up = try compiled("Up", swipe(.up, activation: 0.03))

        // Square keeps the previous verdicts.
        #expect(analyze(right, against: tap, aspectRatio: 1) == .needsChange)
        #expect(analyze(right, against: hold, aspectRatio: 1) == .needsChange)
        // A right swipe activating at 0.03 of the width moves at least 0.040 of
        // the height, even at its most vertical accepted angle: past 0.035.
        #expect(analyze(right, against: tap, aspectRatio: wide) == .qualified)
        #expect(analyze(right, against: hold, aspectRatio: wide) == .qualified)
        #expect(analyze(tap, against: right, aspectRatio: wide) == .qualified)
        // Vertical travel is the same on every trackpad.
        #expect(analyze(up, against: tap, aspectRatio: wide) == .needsChange)
        #expect(analyze(up, against: hold, aspectRatio: wide) == .needsChange)
    }

    @Test("The physical travel bound matches what the runtime accepts")
    func travelBoundMatchesRuntime() throws {
        let rightCone = GestureTravelConversion.minimumPhysicalTravel(
            activationDistance: 0.03,
            direction: .right,
            minimumAlignment: 0.85,
            aspectRatio: wide
        )
        // The most vertical accepted direction is acos(0.85) above horizontal.
        let edge = acos(0.85)
        let expected = 0.03 / hypot(cos(edge) / wide, sin(edge))

        #expect(abs(rightCone - expected) < 0.000_001)
        #expect(
            GestureTravelConversion.minimumPhysicalTravel(
                activationDistance: 0.03,
                direction: .any,
                minimumAlignment: 0.85,
                aspectRatio: wide
            ) == 0.03
        )
        #expect(
            GestureTravelConversion.minimumPhysicalTravel(
                activationDistance: 0.03,
                direction: .right,
                minimumAlignment: 0.85,
                aspectRatio: 1
            ) == 0.03
        )

        // A swipe just inside the cone that just activates moves every contact
        // at least that far, so a tap allowing slightly less cannot match it.
        let angle = edge * 0.98
        let travel = 0.03 / hypot(cos(angle) / wide, sin(angle)) * 1.001
        let normalized = (cos(angle) * travel / wide, sin(angle) * travel)
        var swipeRecognizer = TranslationGestureRecognizer(
            fingerCount: 4,
            direction: .right,
            activationDistance: 0.03,
            minimumDirectionalAlignment: 0.85
        )
        var tapRecognizer = TapGestureRecognizer(fingerCount: 4, maximumMovement: expected * 0.99)
        let vectors = try featureVectors(swipeFrames(travel: normalized), aspectRatio: wide)

        #expect(vectors.map { swipeRecognizer.update($0) }.contains { $0.status == .committed })
        #expect(vectors.map { tapRecognizer.update($0) }.last?.failure == .movementExceeded)
    }

    // MARK: A pause between directional stages

    @Test("A pause between two swipes does not use up the second swipe's duration")
    func pauseBetweenDirectionalStages() throws {
        let rightThenUp = try CompiledGesture(
            displayName: "Right Then Up",
            fingerCountRange: 4...4,
            stages: [
                CompiledGestureStage(primitive: swipe(.right, activation: 0.05, maximumDuration: 0.5)),
                CompiledGestureStage(primitive: swipe(.up, activation: 0.05, maximumDuration: 0.5)),
            ]
        )
        let right = (0.08, 0.0)
        let corner = (0.08, 0.08)
        // Right in 0.1 s, a 0.45 s pause, then a deliberate 0.2 s swipe up:
        // the pause and the swipe together exceed the second stage's 0.5 s.
        let frames =
            landing(at: 1) + move(from: (0, 0), to: right, start: 1.03, frames: 8)
            + rest(at: right, from: 1.15, through: 1.6)
            + move(from: right, to: corner, start: 1.6, frames: 16) + lift(at: 1.82, offset: corner)

        let updates = try runtimeUpdates(frames, gestures: [rightThenUp])

        #expect(updates.contains { $0.committedID == rightThenUp.id })
        #expect(updates.last?.endedID == rightThenUp.id)
    }

    @Test("A pause after a swipe is bounded by that swipe's maximum duration")
    func pauseAfterSwipeIsBounded() throws {
        var recognizer = CompoundGestureRecognizer(
            fingerCount: 4,
            stages: [
                CompiledGestureStage(primitive: swipe(.right, activation: 0.05, maximumDuration: 0.4)),
                CompiledGestureStage(primitive: swipe(.up, activation: 0.05, maximumDuration: 0.4)),
            ]
        )
        let right = (0.08, 0.0)
        let frames =
            [(time: 0.0, contacts: hand)] + move(from: (0, 0), to: right, start: 0, frames: 8)
            + rest(at: right, from: 0.12, through: 1.5) + move(from: right, to: (0.08, 0.08), start: 1.5, frames: 8)

        let evaluations = try featureVectors(frames).map { (elapsed: $0.elapsed, evaluation: recognizer.update($0)) }
        let failure = try #require(evaluations.first { $0.evaluation.status == .failed })

        // The right stage commits near 0.06 s; the pause is absorbed for its
        // 0.4 s, then the up stage gets its own 0.4 s and fails near 0.86 s,
        // long before the hand moves up at 1.5 s.
        #expect(failure.evaluation.failure == .durationExceeded)
        #expect((0.75...1.0).contains(failure.elapsed))
    }

    // MARK: Fixtures

    private let hand = (0..<4).map { index in
        TouchSample(identifier: Int32(index + 1), x: 0.41 + Double(index) * 0.06, y: 0.45 + Double(index % 2) * 0.03)
    }

    private func analyze(
        _ gesture: CompiledGesture,
        against other: CompiledGesture,
        aspectRatio: Double
    ) -> GestureConflictSeverity {
        GestureConflictAnalyzer.analyze(
            gesture,
            customGestures: [other],
            reservations: [],
            surfaceAspectRatio: aspectRatio
        ).outcome
    }

    private func compiled(_ name: String, _ primitive: CompiledGesturePrimitive) throws -> CompiledGesture {
        try CompiledGesture(displayName: name, fingerCountRange: 4...4, primitive: primitive)
    }

    private func swipe(
        _ direction: GestureTranslationDirection,
        activation: Double,
        maximumDuration: TimeInterval = 2
    ) -> CompiledGesturePrimitive {
        .translation(
            direction: direction,
            activationDistance: activation,
            minimumDirectionalAlignment: 0.85,
            maximumDuration: maximumDuration
        )
    }

    /// Fingers land 10 ms apart, as they do on real hardware.
    private func landing(at start: TimeInterval) -> [Frame] {
        (1...hand.count).map { count in (start + Double(count - 1) * 0.01, Array(hand.prefix(count))) }
    }

    /// The hand rests at `offset` with sub-noise jitter, one frame every 20 ms.
    private func rest(at offset: (Double, Double), from start: TimeInterval, through end: TimeInterval) -> [Frame] {
        stride(from: start, through: end + 0.000_001, by: 0.02).enumerated().map { index, time in
            let jitter = index.isMultiple(of: 2) ? 0.000_4 : -0.000_4
            return (time, shifted(hand, by: (offset.0 + jitter, offset.1 - jitter)))
        }
    }

    /// Moves the hand from `origin` to `target` in equal steps 12.5 ms apart.
    private func move(
        from origin: (Double, Double),
        to target: (Double, Double),
        start: TimeInterval,
        frames: Int
    ) -> [Frame] {
        (1...frames).map { step in
            let fraction = Double(step) / Double(frames)
            let offset = (
                origin.0 + (target.0 - origin.0) * fraction,
                origin.1 + (target.1 - origin.1) * fraction
            )
            return (start + Double(step) * 0.0125, shifted(hand, by: offset))
        }
    }

    /// Lifts the fingers in landing order, 15 ms apart.
    private func lift(at start: TimeInterval, offset: (Double, Double)) -> [Frame] {
        let contacts = shifted(hand, by: offset)
        return (1...contacts.count).map { lifted in
            (start + Double(lifted - 1) * 0.015, Array(contacts.dropFirst(lifted)))
        }
    }

    private func swipeFrames(travel: (Double, Double)) -> [Frame] {
        [(time: 0, contacts: hand)] + move(from: (0, 0), to: travel, start: 0, frames: 8)
            + lift(at: 0.12, offset: travel)
    }

    private func recordedExample(
        travel: (Double, Double),
        aspectRatio: Double
    ) throws -> GestureRecordingExample {
        var recorder = try GestureExampleRecorder(expectedFingerCount: 4)
        var accepted: GestureRecordingExample?
        for vector in try featureVectors(swipeFrames(travel: travel), aspectRatio: aspectRatio) {
            if case let .accepted(example) = recorder.append(vector) { accepted = example }
        }
        return try #require(accepted)
    }

    private func runtimeUpdates(
        _ frames: [Frame],
        gestures: [CompiledGesture]
    ) throws -> [GestureArbitrationUpdate] {
        var engine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 1, gestures: gestures)
        )
        return frames.compactMap { engine.process(points: $0.contacts, timestamp: $0.time)?.arbitration }
    }

    private func featureVectors(
        _ frames: [Frame],
        aspectRatio: Double = GestureSurfaceAspect.square
    ) throws -> [GestureFeatureVector] {
        let first = try #require(frames.first)
        let initial = try GestureFrame(sequence: 1, timestamp: first.time, contacts: contacts(first.contacts))
        var extractor = try GestureFeatureExtractor(initialFrame: initial, surfaceAspectRatio: aspectRatio)
        var vectors = [try extractor.update(with: initial)]
        for (index, frame) in frames.enumerated().dropFirst() {
            vectors.append(
                try extractor.update(
                    with: GestureFrame(
                        sequence: UInt64(index + 1),
                        timestamp: frame.time,
                        contacts: contacts(frame.contacts)
                    )
                )
            )
        }
        return vectors
    }

    private func contacts(_ samples: [TouchSample]) -> [GestureFrameContact] {
        samples.map { GestureFrameContact(identifier: $0.identifier, position: NormalizedPoint(x: $0.x, y: $0.y)) }
    }

    private func shifted(_ samples: [TouchSample], by offset: (Double, Double)) -> [TouchSample] {
        samples.map { TouchSample(identifier: $0.identifier, x: $0.x + offset.0, y: $0.y + offset.1) }
    }
}

extension GestureArbitrationUpdate {
    fileprivate var committedID: UUID? {
        switch self {
        case let .committed(summary), let .changed(summary): summary.id
        default: nil
        }
    }

    fileprivate var endedID: UUID? {
        if case let .ended(summary) = self { return summary.id }
        return nil
    }
}
