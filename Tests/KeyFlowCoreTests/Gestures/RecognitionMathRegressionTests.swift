import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Recognition math regressions")
struct RecognitionMathRegressionTests {
    @Test("A committed hold blocked past its maximum duration still wins when the blocker fails")
    func blockedHoldOutlivesItsMaximumDuration() throws {
        let hold = try CompiledGesture(
            displayName: "Hold",
            fingerCountRange: 4...4,
            primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03, maximumDuration: 0.5)
        )
        let holdThenRight = try CompiledGesture(
            displayName: "Hold Then Right",
            fingerCountRange: 4...4,
            stages: [
                CompiledGestureStage(
                    primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03, maximumDuration: 1)
                ),
                CompiledGestureStage(primitive: translation(.right, maximumDuration: 1)),
            ]
        )
        let hand = row(count: 4)
        var frames: [(TimeInterval, [GestureFrameContact])] = stride(from: 0.0, through: 0.7, by: 0.05)
            .map { ($0, hand) }
        frames += [
            (0.75, Array(hand.prefix(3))), (0.77, Array(hand.prefix(2))), (0.79, Array(hand.prefix(1))), (0.81, []),
        ]
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(generation: 1, gestures: [hold, holdThenRight]),
            fingerCount: 4,
            initialZone: .center
        )

        let updates = try featureVectors(frames).map { arbiter.update($0) }

        #expect(updates.contains { $0.committedID == hold.id })
        #expect(updates.last?.endedID == hold.id)

        var recognizer = HoldGestureRecognizer(fingerCount: 4, minimumDuration: 0.2, maximumDuration: 0.5)
        let statuses = try featureVectors(frames).map { recognizer.update($0).status }
        #expect(statuses[8] == .committed)
        #expect(statuses.last == .ended)
    }

    @Test("A direction-change compound tolerates natural overshoot past the first stage")
    func compoundOvershootRebasesAtTheTurn() throws {
        let stages = [
            CompiledGestureStage(primitive: translation(.right, maximumDuration: 0.6)),
            CompiledGestureStage(primitive: translation(.up, maximumDuration: 0.6)),
        ]
        let rightThenUp = try evaluate(stages, path: overshootPath(turn: (0.004, 0.006), then: (0, 0.01)))
        let rightThenDown = try evaluate(stages, path: overshootPath(turn: (0.004, -0.006), then: (0, -0.01)))

        #expect(rightThenUp.contains(.committed))
        #expect(rightThenUp.last == .ended)
        #expect(!rightThenDown.contains(.committed))
        #expect(rightThenDown.last == .failed)
    }

    @Test("A pinch-then-spread compound tolerates pinching past the first activation")
    func compoundScaleOvershootRebasesAtTheTurn() throws {
        let stages = [
            CompiledGestureStage(
                primitive: .scale(direction: .pinch, activationDelta: 0.15, maximumDuration: 0.6)
            ),
            CompiledGestureStage(
                primitive: .scale(direction: .spread, activationDelta: 0.15, maximumDuration: 0.6)
            ),
        ]
        let halfWidths = [0.1, 0.095, 0.09, 0.085, 0.08, 0.075, 0.07, 0.072, 0.076, 0.08, 0.084, 0.088]
        var frames: [(TimeInterval, [GestureFrameContact])] = halfWidths.enumerated().map { index, halfWidth in
            (Double(index) / 60, [contact(1, 0.5 - halfWidth, 0.5), contact(2, 0.5 + halfWidth, 0.5)])
        }
        frames += [(0.2, [contact(1, 0.412, 0.5)]), (0.22, [])]
        var recognizer = CompoundGestureRecognizer(fingerCount: 2, stages: stages)

        let statuses = try featureVectors(frames).map { recognizer.update($0).status }

        #expect(statuses.contains(.committed))
        #expect(statuses.last == .ended)
    }

    @Test("Edge contacts slightly outside the surface are clamped, far ones still fail")
    func edgePositionsAreClamped() throws {
        let frame = try GestureFrame(
            sequence: 1,
            timestamp: 0,
            contacts: [contact(1, 1.03, -0.02), contact(2, 0.5, 0.5)]
        )
        #expect(frame.contacts[0].position == NormalizedPoint(x: 1, y: 0))
        #expect(frame.contacts[1].position == NormalizedPoint(x: 0.5, y: 0.5))
        #expect(throws: GestureFrameValidationError.invalidPosition) {
            try GestureFrame(sequence: 1, timestamp: 0, contacts: [contact(1, 1.06, 0.5)])
        }
        #expect(throws: GestureFrameValidationError.invalidPosition) {
            try GestureFrame(sequence: 1, timestamp: 0, contacts: [contact(1, 0.5, -0.051)])
        }

        let swipe = try CompiledGesture(
            displayName: "Right",
            fingerCountRange: 2...2,
            primitive: translation(.right, maximumDuration: 2)
        )
        var engine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 2, gestures: [swipe])
        )
        _ = engine.process(points: [touch(1, 0.84, 0.5)], timestamp: 0)
        let updates = [0.86, 0.92, 0.98, 1.01, 1.02].enumerated().map { index, x in
            engine.process(
                points: [touch(1, x, 0.5), touch(2, x + 0.02, 0.51)],
                timestamp: 0.01 + Double(index) / 60
            )
        }
        let lift = engine.process(points: [touch(1, 1.02, 0.5)], timestamp: 0.1)
        let ended = engine.process(points: [], timestamp: 0.12)

        #expect(updates.contains { $0?.arbitration.committedID == swipe.id })
        #expect(updates.allSatisfy { $0?.arbitration.isCancellation == false })
        #expect(lift?.arbitration.isCancellation == false)
        #expect(ended?.arbitration.endedID == swipe.id)
    }

    @Test("Early-reservation owners are published even below the summary cap")
    func reservationOwnerIsAlwaysPublished() throws {
        let compounds = try (0..<9).map { index in
            try CompiledGesture(
                displayName: "Compound \(index)",
                fingerCountRange: 4...4,
                stages: [
                    CompiledGestureStage(primitive: translation(.right, activation: 0.2)),
                    CompiledGestureStage(primitive: translation(.up, activation: 0.2)),
                    CompiledGestureStage(primitive: translation(.left, activation: 0.2)),
                ],
                userOrder: index
            )
        }
        let owner = try CompiledGesture(
            displayName: "Reserved Right",
            fingerCountRange: 4...4,
            initialZone: .center,
            primitive: translation(.right, activation: 0.2)
        )
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(generation: 3, gestures: compounds + [owner]),
            fingerCount: 4,
            initialZone: .center
        )
        let hand = row(count: 4)

        let vectors = try featureVectors([(0, hand), (0.02, hand)])
        _ = arbiter.update(vectors[0])
        guard case let .possible(summaries) = arbiter.update(vectors[1]) else {
            Issue.record("Expected every candidate to remain possible")
            return
        }

        #expect(owner.specificity < compounds[0].specificity)
        #expect(summaries.contains { $0.id == owner.id })
        #expect(summaries.count == GestureArbiter.maximumPublishedCandidateCount)
    }

    @Test("A zone stage that starts in the initial zone counts that zone once")
    func zoneSpecificityCountsOnce() throws {
        let zoneOnly = CompiledGesturePrimitive.zone(start: .upperLeft, end: .lowerRight)
        let bound = try CompiledGesture(
            displayName: "Bound",
            fingerCountRange: 4...4,
            initialZone: .upperLeft,
            primitive: zoneOnly
        )
        let unbound = try CompiledGesture(
            displayName: "Unbound",
            fingerCountRange: 4...4,
            primitive: zoneOnly
        )
        let boundSwipe = try CompiledGesture(
            displayName: "Bound Swipe",
            fingerCountRange: 4...4,
            initialZone: .upperLeft,
            primitive: translation(.right, maximumDuration: 2)
        )
        let swipe = try CompiledGesture(
            displayName: "Swipe",
            fingerCountRange: 4...4,
            primitive: translation(.right, maximumDuration: 2)
        )

        #expect(bound.specificity == unbound.specificity)
        #expect(bound.specificity == 4)
        #expect(boundSwipe.specificity == swipe.specificity + 1)
    }

    @Test("Session cancellations carry the exact extraction failure")
    func sessionMapsExtractionErrors() throws {
        let initial = try GestureFrame(sequence: 1, timestamp: 1, contacts: Array(row(count: 2)))
        var regressed = try GestureSession(generation: 1, initialFrame: initial)
        #expect(
            regressed.update(with: try GestureFrame(sequence: 2, timestamp: 0.5, contacts: row(count: 2)))
                == .cancelled(.extractionFailed(.timestampRegressed))
        )

        var grown = try GestureSession(generation: 2, initialFrame: initial)
        #expect(
            grown.update(with: try GestureFrame(sequence: 2, timestamp: 1.1, contacts: row(count: 3)))
                == .cancelled(.extractionFailed(.contactCountIncreased))
        )

        var released = try GestureSession(generation: 3, initialFrame: initial)
        let empty = try GestureFrame(sequence: 2, timestamp: 1.1, contacts: [])
        guard case .ended = released.update(with: empty) else {
            Issue.record("Expected the session to end on release")
            return
        }
        #expect(
            released.update(with: try GestureFrame(sequence: 3, timestamp: 1.2, contacts: []))
                == .cancelled(.extractionFailed(.sessionAlreadyReleased))
        )
    }

    @Test("A sequential lift matches only distinct, deliberately spaced releases")
    func sequentialLiftRequiresDistinctReleases() throws {
        let hand = row(count: 4)
        let together = try releaseStatuses(hand: hand, releaseTimes: [0.3, 0.3, 0.3, 0.3])
        let nearlyTogether = try releaseStatuses(hand: hand, releaseTimes: [0.3, 0.306, 0.312, 0.318])
        let deliberate = try releaseStatuses(hand: hand, releaseTimes: [0.3, 0.42, 0.55, 0.68])

        #expect(together.last == .failed)
        #expect(nearlyTogether.last == .failed)
        #expect(deliberate.last == .ended)

        let tap = try CompiledGesture(
            displayName: "Tap",
            fingerCountRange: 4...4,
            primitive: .tap(maximumDuration: 0.5, maximumMovement: 0.03)
        )
        let sequence = try CompiledGesture(
            displayName: "Sequential Lift",
            fingerCountRange: 4...4,
            primitive: .contactSequence(releaseOrder: [1, 2, 3, 4], maximumDuration: 3)
        )
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(generation: 4, gestures: [tap, sequence]),
            fingerCount: 4,
            initialZone: .center
        )
        let updates = try featureVectors(liftFrames(hand: hand, releaseTimes: [0.2, 0.207, 0.213, 0.22]))
            .map { arbiter.update($0) }

        #expect(sequence.specificity > tap.specificity)
        #expect(updates.last?.endedID == tap.id)
    }

    @Test("Live features and compound rebasing share one principal-axis classification")
    func principalAxisIsShared() throws {
        #expect(GesturePrincipalAxis(translation: NormalizedVector(x: 0.001, y: 0.001)) == .stationary)
        #expect(GesturePrincipalAxis(translation: NormalizedVector(x: -0.05, y: 0.01)) == .horizontal)
        #expect(GesturePrincipalAxis(translation: NormalizedVector(x: 0.01, y: 0.05)) == .vertical)
        #expect(GesturePrincipalAxis(translation: NormalizedVector(x: 0.04, y: -0.04)) == .diagonal)

        let hand = row(count: 3)
        let vectors = try featureVectors([
            (0, hand), (0.05, shifted(hand, by: (0.06, 0))), (0.1, shifted(hand, by: (0.07, 0.06))),
        ])
        let rebased = GestureFeatureRebaser.rebase(vectors[2], from: vectors[1])

        #expect(vectors[1].principalAxis == .horizontal)
        #expect(vectors[2].principalAxis == GesturePrincipalAxis(translation: vectors[2].translation))
        #expect(rebased.principalAxis == .vertical)
        #expect(rebased.principalAxis == GesturePrincipalAxis(translation: rebased.translation))
    }

    private func evaluate(
        _ stages: [CompiledGestureStage],
        path: [(Double, Double)]
    ) throws -> [GesturePrimitiveStatus] {
        let hand = row(count: 3)
        var frames: [(TimeInterval, [GestureFrameContact])] = path.enumerated().map { index, offset in
            (Double(index) / 120, shifted(hand, by: offset))
        }
        let last = try #require(path.last)
        let end = Double(path.count) / 120
        frames += [
            (end, Array(shifted(hand, by: last).prefix(2))),
            (end + 0.012, Array(shifted(hand, by: last).prefix(1))),
            (end + 0.024, []),
        ]
        var recognizer = CompoundGestureRecognizer(fingerCount: 3, stages: stages)
        return try featureVectors(frames).map { recognizer.update($0).status }
    }

    /// Swipes right 0.12 (more than twice the 0.05 activation), rounds the
    /// corner over three frames, then continues in the second direction.
    private func overshootPath(
        turn: (Double, Double),
        then step: (Double, Double)
    ) -> [(Double, Double)] {
        var path = (0...12).map { (0.01 * Double($0), 0.0) }
        var position = (0.12, 0.0)
        for _ in 0..<3 {
            position = (position.0 + turn.0, position.1 + turn.1)
            path.append(position)
        }
        for _ in 0..<8 {
            position = (position.0 + step.0, position.1 + step.1)
            path.append(position)
        }
        return path
    }

    private func releaseStatuses(
        hand: [GestureFrameContact],
        releaseTimes: [TimeInterval]
    ) throws -> [GesturePrimitiveStatus] {
        var recognizer = ContactSequenceGestureRecognizer(
            fingerCount: hand.count,
            expectedReleaseOrder: Array(1...hand.count)
        )
        return try featureVectors(liftFrames(hand: hand, releaseTimes: releaseTimes))
            .map { recognizer.update($0).status }
    }

    /// Lifts `hand[i]` at `releaseTimes[i]`; equal times lift in one frame.
    private func liftFrames(
        hand: [GestureFrameContact],
        releaseTimes: [TimeInterval]
    ) -> [(TimeInterval, [GestureFrameContact])] {
        var frames = [(0.0, hand), (0.1, hand)]
        for time in Set(releaseTimes).sorted() {
            frames.append((time, hand.indices.filter { releaseTimes[$0] > time }.map { hand[$0] }))
        }
        return frames
    }

    private func translation(
        _ direction: GestureTranslationDirection,
        activation: Double = 0.05,
        maximumDuration: TimeInterval = 2
    ) -> CompiledGesturePrimitive {
        .translation(
            direction: direction,
            activationDistance: activation,
            minimumDirectionalAlignment: 0.85,
            maximumDuration: maximumDuration
        )
    }

    private func featureVectors(
        _ frames: [(TimeInterval, [GestureFrameContact])]
    ) throws -> [GestureFeatureVector] {
        let first = try #require(frames.first)
        let initial = try GestureFrame(sequence: 1, timestamp: first.0, contacts: first.1)
        var extractor = try GestureFeatureExtractor(initialFrame: initial)
        var vectors = [try extractor.update(with: initial)]
        for (index, frame) in frames.enumerated().dropFirst() {
            vectors.append(
                try extractor.update(
                    with: GestureFrame(sequence: UInt64(index + 1), timestamp: frame.0, contacts: frame.1)
                )
            )
        }
        return vectors
    }

    private func row(count: Int) -> [GestureFrameContact] {
        (0..<count).map { contact(Int32($0 + 1), 0.4 + Double($0) * 0.05, 0.4 + Double($0 % 2) * 0.01) }
    }

    private func shifted(
        _ contacts: [GestureFrameContact],
        by offset: (Double, Double)
    ) -> [GestureFrameContact] {
        contacts.map { contact($0.identifier, $0.position.x + offset.0, $0.position.y + offset.1) }
    }

    private func contact(_ identifier: Int32, _ x: Double, _ y: Double) -> GestureFrameContact {
        GestureFrameContact(identifier: identifier, position: NormalizedPoint(x: x, y: y))
    }

    private func touch(_ identifier: Int32, _ x: Double, _ y: Double) -> TouchSample {
        TouchSample(identifier: identifier, x: x, y: y)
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

    fileprivate var isCancellation: Bool {
        if case .cancelled = self { return true }
        return false
    }
}
