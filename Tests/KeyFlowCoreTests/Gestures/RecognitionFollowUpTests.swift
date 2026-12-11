import Foundation
import Testing

@testable import KeyFlowCore

/// Follow-ups to the recognition audit: a compound stage that follows a
/// stationary stage starts when the hand starts it (NF-2), and direction and
/// contact movement are measured in physical proportions (NF-4).
///
/// Runtime tests land and lift fingers a few milliseconds apart, as real
/// hardware does. Recognizer tests start once every finger is down, which is
/// where the runtime starts its session too.
@Suite("Recognition follow-up regressions")
struct RecognitionFollowUpTests {
    private typealias Frame = (time: TimeInterval, contacts: [TouchSample])

    // MARK: A rest before the next compound stage (NF-2)

    @Test("Resting past a hold before swiping does not use up the swipe's duration (NF-2)")
    func restAfterHoldDoesNotCountAgainstSwipe() throws {
        let holdThenRight = try compound(
            "Hold Then Right",
            .hold(minimumDuration: 0.2, maximumMovement: 0.03, maximumDuration: 1),
            translation(.right, maximumDuration: 0.4)
        )
        let travel = (0.08, 0.0)
        // The hold commits 0.2 s after the last finger lands at 1.03; the hand
        // then rests for another 0.75 s, longer than the swipe may take.
        let frames =
            landing(at: 1) + rest(from: 1.05, through: 1.99)
            + swipe(by: travel, from: 1.99) + lift(at: 2.14, offset: travel)

        let updates = try runtimeUpdates(frames, gestures: [holdThenRight])

        #expect(updates.contains { $0.committedID == holdThenRight.id })
        #expect(updates.last?.endedID == holdThenRight.id)
    }

    @Test("Waiting after a hold is bounded by the hold's own maximum duration (NF-2)")
    func restAfterHoldIsBounded() throws {
        var recognizer = CompoundGestureRecognizer(
            fingerCount: 4,
            stages: [
                CompiledGestureStage(
                    primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03, maximumDuration: 0.5)
                ),
                CompiledGestureStage(primitive: translation(.right, maximumDuration: 0.4)),
            ]
        )
        let vectors = try featureVectors(rest(from: 0, through: 1.3) + swipe(by: (0.08, 0), from: 1.3))

        let evaluations = vectors.map { (elapsed: $0.elapsed, evaluation: recognizer.update($0)) }
        let failure = try #require(evaluations.first { $0.evaluation.status == .failed })

        // The hold commits at 0.2 and the rest is absorbed until 0.7. The swipe
        // stage then has its own 0.4 s, so it fails at about 1.1 instead of 0.6,
        // and never waits for the swipe that starts at 1.3.
        #expect(failure.evaluation.failure == .durationExceeded)
        #expect((1.0...1.2).contains(failure.elapsed))
        #expect(!evaluations.contains { $0.evaluation.status == .committed })
    }

    @Test("A slow drift after a hold is movement, not a rest that never ends (NF-2)")
    func driftAfterHoldIsNotRest() throws {
        var recognizer = CompoundGestureRecognizer(
            fingerCount: 4,
            stages: [
                CompiledGestureStage(
                    primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03, maximumDuration: 1)
                ),
                CompiledGestureStage(primitive: translation(.right, maximumDuration: 0.4)),
            ]
        )
        // After 0.2 s the hand creeps right at 0.05 per second; it would take a
        // second to reach the 0.05 activation.
        var frames = rest(from: 0, through: 0.2)
        for step in 1...80 {
            let time = 0.2 + Double(step) * 0.0125
            frames.append((time, shifted(hand, by: (0.05 * (time - 0.2), 0))))
        }

        let evaluations = try featureVectors(frames).map { (elapsed: $0.elapsed, evaluation: recognizer.update($0)) }
        let failure = try #require(evaluations.first { $0.evaluation.status == .failed })

        #expect(failure.evaluation.failure == .durationExceeded)
        #expect(failure.elapsed < 0.7)
    }

    @Test("A swipe after a zone stage is timed from when the hand leaves its rest (NF-2)")
    func restAfterZoneDoesNotCountAgainstSwipe() throws {
        let zoneThenRight = try compound(
            "Center Then Right",
            initialZone: .center,
            .zone(start: .center, end: nil),
            translation(.right, maximumDuration: 0.5)
        )
        let travel = (0.08, 0.0)
        // The zone commits on landing. A 0.42 s rest and a deliberate 0.2 s
        // swipe add up to more than the swipe's 0.5 s maximum.
        let frames =
            landing(at: 1) + rest(from: 1.05, through: 1.45)
            + swipe(by: travel, from: 1.45, frames: 16) + lift(at: 1.7, offset: travel)

        let updates = try runtimeUpdates(frames, gestures: [zoneThenRight])

        #expect(updates.contains { $0.committedID == zoneThenRight.id })
        #expect(updates.last?.endedID == zoneThenRight.id)
    }

    @Test("A sequential lift after a zone stage is timed from the first lift (NF-2)")
    func restAfterZoneDoesNotCountAgainstSequence() throws {
        let zoneThenLift = try compound(
            "Center Then Lift",
            initialZone: .center,
            .zone(start: .center, end: nil),
            .contactSequence(releaseOrder: [1, 2, 3, 4], maximumDuration: 0.6)
        )
        // Fingers lift deliberately 0.1 s apart after a half-second rest.
        let frames = landing(at: 1) + rest(from: 1.05, through: 1.55) + lift(at: 1.6, interval: 0.1)

        let updates = try runtimeUpdates(frames, gestures: [zoneThenLift])

        #expect(updates.last?.endedID == zoneThenLift.id)
    }

    // MARK: Physical direction and movement (NF-4)

    @Test("Diagonal direction is judged in physical proportions on a wide trackpad (NF-4)")
    func diagonalDirectionIsPhysical() throws {
        let wide = 1.6
        // 45° on the glass moves x by 1/1.6 of y in normalized coordinates.
        let physicalDiagonal = try upperRightStatuses(travel: (0.025 / wide, 0.025), aspectRatio: wide)
        let stretchedDiagonal = try upperRightStatuses(travel: (0.025, 0.025), aspectRatio: wide)
        let squareDiagonal = try upperRightStatuses(travel: (0.025, 0.025), aspectRatio: 1)

        #expect(physicalDiagonal.contains { $0.status == .committed })
        #expect(physicalDiagonal.last?.status == .ended)
        #expect(stretchedDiagonal.last?.failure == .directionMismatch)
        #expect(squareDiagonal.contains { $0.status == .committed })
    }

    @Test("Contact movement counts the same physical distance in every direction (NF-4)")
    func contactMovementIsPhysical() throws {
        let sideways = try holdStatuses(drift: (0.02, 0), aspectRatio: 1.6)
        let upward = try holdStatuses(drift: (0, 0.02), aspectRatio: 1.6)
        let squareSideways = try holdStatuses(drift: (0.02, 0), aspectRatio: 1)
        let drifted = try featureVectors(driftFrames(drift: (0.02, 0)), aspectRatio: 1.6)

        // 0.02 of the width is 0.032 of the height on a 1.6:1 surface.
        #expect(sideways.last?.failure == .movementExceeded)
        #expect(upward.contains { $0.status == .committed })
        #expect(squareSideways.contains { $0.status == .committed })
        let movement = try #require(drifted.last { $0.contactCount > 0 }).maximumContactMovement
        #expect(abs(movement - 0.032) < 0.000_001)
    }

    @Test("A square surface keeps the legacy normalized values exactly (NF-4)")
    func squareSurfaceKeepsLegacyValues() throws {
        let moved = shifted(hand, by: (0.03, 0.04))
        let vectors = try featureVectors([(0, hand), (0.1, moved)])
        let vector = try #require(vectors.last)
        let expected = zip(hand, moved).map { hypot($1.x - $0.x, $1.y - $0.y) }.max()

        #expect(vector.maximumContactMovement == expected)
        #expect(vector.physicalTranslation == vector.translation)
        #expect(vector.principalAxis == GesturePrincipalAxis(translation: vector.translation))
    }

    @Test("Rebased contact movement is per-contact movement since the stage began (NF-4)")
    func rebasedMovementIsSinceStageStart() throws {
        let frames: [Frame] = [
            (0, hand), (0.1, shifted(hand, by: (0.1, 0))),
            (0.2, shifted(hand, by: (0.05, 0))), (0.3, shifted(hand, by: (0.1, 0))),
        ]
        let square = try featureVectors(frames)
        let wide = try featureVectors(frames, aspectRatio: 1.6)

        let back = GestureFeatureRebaser.rebase(square[2], from: square[1])
        let returned = GestureFeatureRebaser.rebase(
            square[3],
            from: square[1],
            stageMovement: back.maximumContactMovement
        )
        let wideBack = GestureFeatureRebaser.rebase(wide[2], from: wide[1])

        // The session maximum did not grow, but every contact moved 0.05.
        #expect(square[2].maximumContactMovement <= square[1].maximumContactMovement)
        #expect(abs(back.maximumContactMovement - 0.05) < 0.000_001)
        #expect(abs(returned.maximumContactMovement - 0.05) < 0.000_001)
        #expect(abs(wideBack.maximumContactMovement - 0.08) < 0.000_001)
    }

    @Test("A movement-limited stage sees the hand move back after a swipe (NF-4)")
    func movementLimitedStageSeesMotionSinceItBegan() throws {
        // The editor never builds this order, but the engine runs any stages.
        var recognizer = CompoundGestureRecognizer(
            fingerCount: 4,
            stages: [
                CompiledGestureStage(primitive: translation(.right, maximumDuration: 1)),
                CompiledGestureStage(
                    primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.02, maximumDuration: 1)
                ),
            ]
        )
        let travel = (0.1, 0.0)
        var frames = [(time: 0.0, contacts: hand)] + swipe(by: travel, from: 0)
        for step in 1...4 {
            frames.append((0.1 + Double(step) * 0.0125, shifted(hand, by: (0.1 - 0.0125 * Double(step), 0))))
        }
        frames += rest(from: 0.17, through: 0.6, offset: (0.05, 0)) + lift(at: 0.62, offset: (0.05, 0))

        let evaluations = try featureVectors(frames).map { recognizer.update($0) }

        #expect(!evaluations.contains { $0.status == .committed })
        #expect(evaluations.contains { $0.failure == .movementExceeded })
    }

    @Test("Derived alignment is learned in the physical proportions the runtime uses (NF-4)")
    func derivedAlignmentIsPhysical() throws {
        let wide = 1.6
        let travel = (0.06 / wide, 0.06)
        let examples = try (0..<3).map { _ in try recordedExample(travel: travel, aspectRatio: wide) }

        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Up Right",
            intent: .translation(.upperRight),
            fingerCount: 4,
            positiveExamples: examples
        )
        guard case let .translation(_, _, alignment) = derived.definition.stages[0].primitive else {
            Issue.record("Expected a translation")
            return
        }
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(generation: 1, gestures: [derived.compiledGesture]),
            fingerCount: 4,
            initialZone: .center
        )
        let updates = try featureVectors(swipeFrames(travel: travel), aspectRatio: wide).map { arbiter.update($0) }

        // A physically 45° swipe aligns fully; normalized space would read it
        // as 13° off and learn a looser 0.92.
        #expect(abs(alignment - 0.95) < 0.000_001)
        #expect(updates.last?.endedID == derived.compiledGesture.id)
    }

    // MARK: Fixtures

    private let hand = (0..<4).map { index in
        TouchSample(identifier: Int32(index + 1), x: 0.41 + Double(index) * 0.06, y: 0.48 + Double(index % 2) * 0.03)
    }

    /// Fingers land 10 ms apart, as they do on real hardware.
    private func landing(at start: TimeInterval) -> [Frame] {
        (1...hand.count).map { count in (start + Double(count - 1) * 0.01, Array(hand.prefix(count))) }
    }

    /// The hand rests with sub-noise jitter, one frame every 20 ms.
    private func rest(
        from start: TimeInterval,
        through end: TimeInterval,
        offset: (Double, Double) = (0, 0)
    ) -> [Frame] {
        stride(from: start, through: end + 0.000_001, by: 0.02).enumerated().map { index, time in
            let jitter = index.isMultiple(of: 2) ? 0.000_4 : -0.000_4
            return (time, shifted(hand, by: (offset.0 + jitter, offset.1 - jitter)))
        }
    }

    /// Moves the whole hand by `travel` in equal steps 12.5 ms apart.
    private func swipe(by travel: (Double, Double), from start: TimeInterval, frames: Int = 8) -> [Frame] {
        (1...frames).map { step in
            let fraction = Double(step) / Double(frames)
            return (start + Double(step) * 0.0125, shifted(hand, by: (travel.0 * fraction, travel.1 * fraction)))
        }
    }

    /// Lifts the fingers in landing order, `interval` apart.
    private func lift(
        at start: TimeInterval,
        offset: (Double, Double) = (0, 0),
        interval: TimeInterval = 0.015
    ) -> [Frame] {
        let contacts = shifted(hand, by: offset)
        return (1...contacts.count).map { lifted in
            (start + Double(lifted - 1) * interval, Array(contacts.dropFirst(lifted)))
        }
    }

    private func swipeFrames(travel: (Double, Double)) -> [Frame] {
        [(0, hand)] + swipe(by: travel, from: 0) + lift(at: 0.12, offset: travel)
    }

    /// One finger slides by `drift` over 0.2 s while the others stay down.
    private func driftFrames(drift: (Double, Double)) -> [Frame] {
        var frames: [Frame] = []
        for step in 0...25 {
            let fraction = min(Double(step) / 10, 1)
            var contacts = hand
            contacts[1] = TouchSample(
                identifier: hand[1].identifier,
                x: hand[1].x + drift.0 * fraction,
                y: hand[1].y + drift.1 * fraction
            )
            frames.append((Double(step) * 0.02, contacts))
        }
        let resting = frames[frames.count - 1].contacts
        return frames
            + (1...hand.count).map { lifted in
                (0.52 + Double(lifted - 1) * 0.015, Array(resting.dropFirst(lifted)))
            }
    }

    private func upperRightStatuses(
        travel: (Double, Double),
        aspectRatio: Double
    ) throws -> [GesturePrimitiveEvaluation] {
        var recognizer = TranslationGestureRecognizer(
            fingerCount: 4,
            direction: .upperRight,
            activationDistance: 0.02,
            minimumDirectionalAlignment: 0.98
        )
        return try featureVectors(swipeFrames(travel: travel), aspectRatio: aspectRatio).map {
            recognizer.update($0)
        }
    }

    private func holdStatuses(
        drift: (Double, Double),
        aspectRatio: Double
    ) throws -> [GesturePrimitiveEvaluation] {
        var recognizer = HoldGestureRecognizer(fingerCount: 4, minimumDuration: 0.3, maximumMovement: 0.025)
        return try featureVectors(driftFrames(drift: drift), aspectRatio: aspectRatio).map {
            recognizer.update($0)
        }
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

    private func compound(
        _ name: String,
        initialZone: GestureSurfaceZone? = nil,
        _ first: CompiledGesturePrimitive,
        _ second: CompiledGesturePrimitive
    ) throws -> CompiledGesture {
        try CompiledGesture(
            displayName: name,
            fingerCountRange: 4...4,
            initialZone: initialZone,
            stages: [CompiledGestureStage(primitive: first), CompiledGestureStage(primitive: second)]
        )
    }

    private func translation(
        _ direction: GestureTranslationDirection,
        maximumDuration: TimeInterval
    ) -> CompiledGesturePrimitive {
        .translation(
            direction: direction,
            activationDistance: 0.05,
            minimumDirectionalAlignment: 0.85,
            maximumDuration: maximumDuration
        )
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
