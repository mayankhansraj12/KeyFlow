import Foundation
import Testing

@testable import KeyFlowCore

/// Fingers land and lift a few milliseconds apart on real hardware. These
/// fixtures reproduce that so a partial release can never look like motion.
@Suite("Staggered lift recognition")
struct StaggeredLiftRecognitionTests {
    @Test("A three-finger tap lifted end-finger-first stays a tap, not a swipe")
    func tapWithStaggeredLiftIsNotASwipe() throws {
        let row = [contact(1, 0.44, 0.5), contact(2, 0.5, 0.5), contact(3, 0.56, 0.5)]
        let vectors = try featureVectors(
            [
                (0, row),
                (0.04, shifted(row, by: (0.001, 0.001))),
                (0.08, shifted(row, by: (0.002, 0))),
                (0.11, Array(shifted(row, by: (0.002, 0)).prefix(2))),
                (0.125, Array(shifted(row, by: (0.002, 0)).prefix(1))),
                (0.14, []),
            ]
        )
        for vector in vectors {
            #expect(vector.translation.magnitude < 0.005)
            #expect(vector.centroidDelta.magnitude < 0.005)
        }

        let tap = try CompiledGesture(
            displayName: "Tap",
            fingerCountRange: 3...3,
            primitive: .tap(maximumDuration: 0.4, maximumMovement: 0.03)
        )
        let swipe = try CompiledGesture(
            displayName: "Left",
            fingerCountRange: 3...3,
            primitive: .translation(
                direction: .left,
                activationDistance: 0.02,
                minimumDirectionalAlignment: 0.82,
                maximumDuration: 1
            )
        )
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(generation: 1, gestures: [tap, swipe]),
            fingerCount: 3,
            initialZone: .center
        )
        let updates = vectors.map { arbiter.update($0) }

        #expect(!updates.contains { $0.summaryID == swipe.id })
        #expect(updates.last?.endedID == tap.id)
    }

    @Test("Lifting one of two fingers after a scroll does not commit a pinch")
    func scrollThenLiftIsNotAPinch() throws {
        let pair = [contact(1, 0.45, 0.6), contact(2, 0.55, 0.6)]
        var frames: [(TimeInterval, [GestureFrameContact])] = []
        for step in 0...10 {
            frames.append((Double(step) / 120, shifted(pair, by: (0, -0.005 * Double(step)))))
        }
        let scrolled = shifted(pair, by: (0, -0.05))
        frames.append((0.1, [scrolled[0]]))
        frames.append((0.12, [shifted([scrolled[0]], by: (0, -0.002))[0]]))
        frames.append((0.14, []))
        let vectors = try featureVectors(frames)
        var pinch = ScaleGestureRecognizer(fingerCount: 2, direction: .pinch, activationDelta: 0.15)

        let statuses = vectors.map { pinch.update($0).status }

        #expect(!statuses.contains(.committed))
        #expect(statuses.last == .failed)
        for vector in vectors { #expect(abs(vector.scale - 1) < 0.01) }
    }

    @Test("A partial release leaves rotation where the full hand left it")
    func staggeredLiftDoesNotRotate() throws {
        let arc = [contact(1, 0.44, 0.5), contact(2, 0.5, 0.52), contact(3, 0.56, 0.5)]
        let vectors = try featureVectors(
            [
                (0, arc),
                (0.05, arc),
                (0.1, Array(arc.prefix(2))),
                (0.12, Array(arc.prefix(1))),
                (0.14, []),
            ]
        )
        var clockwise = RotationGestureRecognizer(fingerCount: 3, direction: .clockwise)

        let statuses = vectors.map { clockwise.update($0).status }

        #expect(!statuses.contains(.committed))
        for vector in vectors { #expect(abs(vector.rotationRadians) < 0.01) }
    }

    @Test("A committed rotation keeps its angle through a staggered lift")
    func committedRotationStaysContinuous() throws {
        let arc = [contact(1, 0.44, 0.5), contact(2, 0.5, 0.52), contact(3, 0.56, 0.5)]
        var frames: [(TimeInterval, [GestureFrameContact])] = []
        for step in 0...6 {
            frames.append((Double(step) * 0.02, rotated(arc, by: -0.06 * Double(step))))
        }
        let turned = rotated(arc, by: -0.36)
        frames.append((0.14, [turned[0], turned[2]]))
        frames.append((0.155, [turned[2]]))
        frames.append((0.17, []))
        let vectors = try featureVectors(frames)
        var clockwise = RotationGestureRecognizer(
            fingerCount: 3,
            direction: .clockwise,
            activationRadians: 0.2
        )

        let statuses = vectors.map { clockwise.update($0).status }
        let fullHandRotation = vectors[6].rotationRadians

        #expect(statuses.contains(.committed))
        #expect(statuses.last == .ended)
        #expect(abs(fullHandRotation + 0.36) < 0.01)
        for vector in vectors.suffix(3) {
            #expect(abs(vector.rotationRadians - fullHandRotation) < 0.01)
        }
    }

    @Test("The end zone is where the hand stopped, not where the last finger was")
    func endZoneSurvivesStaggeredLift() throws {
        let start = [contact(1, 0.42, 0.5), contact(2, 0.5, 0.5), contact(3, 0.58, 0.5)]
        var frames: [(TimeInterval, [GestureFrameContact])] = []
        for step in 0...10 {
            let progress = Double(step) / 10
            frames.append((Double(step) * 0.03, shifted(start, by: (0.22 * progress, 0.3 * progress))))
        }
        let stopped = shifted(start, by: (0.22, 0.3))
        frames.append((0.33, Array(stopped.prefix(2))))
        frames.append((0.35, Array(stopped.prefix(1))))
        frames.append((0.37, []))
        let vectors = try featureVectors(frames)
        var recognizer = ZoneGestureRecognizer(
            fingerCount: 3,
            startZone: .center,
            endZone: .upperRight
        )

        let evaluations = vectors.map { recognizer.update($0) }

        #expect(stopped[0].position.x < 2.0 / 3)
        #expect(vectors.last?.currentZone == .upperRight)
        #expect(evaluations.last?.status == .ended)
    }

    @Test("A traced shape keeps its outline through a staggered lift")
    func shapeSurvivesStaggeredLift() throws {
        let corners = lPath(origin: NormalizedPoint(x: 0.3, y: 0.3), size: 0.2)
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [corners, corners, corners],
            isScaleInvariant: true,
            isRotationInvariant: false,
            requiredSimilarity: 0.95
        )
        let row = [contact(1, -0.08, 0), contact(2, 0, 0), contact(3, 0.08, 0)]
        var frames: [(TimeInterval, [GestureFrameContact])] = []
        for (index, point) in corners.enumerated() {
            frames.append((Double(index) * 0.03, shifted(row, by: (point.x, point.y))))
        }
        let end = try #require(corners.last)
        let lifted = shifted(row, by: (end.x, end.y))
        let liftStart = Double(corners.count) * 0.03
        frames.append((liftStart, Array(lifted.prefix(2))))
        frames.append((liftStart + 0.015, Array(lifted.prefix(1))))
        frames.append((liftStart + 0.03, []))
        let vectors = try featureVectors(frames)
        var recognizer = ShapeGestureRecognizer(fingerCount: 3, template: template)

        let evaluations = vectors.map { recognizer.update($0) }

        for vector in vectors.suffix(3) {
            #expect(abs(vector.centroid.x - end.x) < 0.001)
            #expect(abs(vector.centroid.y - end.y) < 0.001)
        }
        #expect(evaluations.last?.status == .ended)
    }

    @Test("A blocked hold still wins when the fingers lift one at a time")
    func holdSurvivesStaggeredLiftAgainstASwipe() throws {
        let hand = (1...4).map { contact(Int32($0), 0.41 + Double($0) * 0.04, 0.5) }
        var frames: [(TimeInterval, [GestureFrameContact])] = []
        for step in 0...12 {
            let jitter = step.isMultiple(of: 2) ? 0.0 : 0.001
            frames.append((Double(step) * 0.04, shifted(hand, by: (jitter, 0))))
        }
        frames.append((0.5, Array(hand.prefix(3))))
        frames.append((0.52, Array(hand.prefix(2))))
        frames.append((0.54, Array(hand.prefix(1))))
        frames.append((0.56, []))
        let vectors = try featureVectors(frames)
        let hold = try CompiledGesture(
            displayName: "Hold",
            fingerCountRange: 4...4,
            primitive: .hold(minimumDuration: 0.3, maximumMovement: 0.02, maximumDuration: 0.6)
        )
        let swipe = try CompiledGesture(
            displayName: "Left",
            fingerCountRange: 4...4,
            primitive: .translation(
                direction: .left,
                activationDistance: 0.015,
                minimumDirectionalAlignment: 0.82,
                maximumDuration: 2
            )
        )
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(generation: 2, gestures: [hold, swipe]),
            fingerCount: 4,
            initialZone: .center
        )

        let updates = vectors.map { arbiter.update($0) }

        #expect(!updates.contains { $0.summaryID == swipe.id })
        #expect(updates.contains { $0.committedID == hold.id })
        #expect(updates.last?.endedID == hold.id)
    }

    @Test("A committed continuous swipe gains no motion step from staggered landing or lifting")
    func continuousSwipeHasNoLiftJump() throws {
        let gesture = try CompiledGesture(
            displayName: "Right",
            fingerCountRange: 3...3,
            primitive: .translation(
                direction: .right,
                activationDistance: 0.03,
                minimumDirectionalAlignment: 0.82,
                maximumDuration: 2
            )
        )
        var engine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 3, gestures: [gesture])
        )
        let row = [touch(1, 0.36, 0.5), touch(2, 0.42, 0.51), touch(3, 0.48, 0.5)]
        var updates: [CustomGestureRuntimeUpdate?] = []
        updates.append(engine.process(points: [row[1]], timestamp: 0))
        updates.append(engine.process(points: [row[1], row[0]], timestamp: 0.012))
        for step in 0...12 {
            let moved = row.map { touch($0.identifier, $0.x + 0.01 * Double(step), $0.y) }
            updates.append(engine.process(points: moved, timestamp: 0.02 + Double(step) / 120))
        }
        let stopped = row.map { touch($0.identifier, $0.x + 0.12, $0.y) }
        let liftUpdates = [
            engine.process(points: Array(stopped.prefix(2)), timestamp: 0.13),
            engine.process(points: Array(stopped.prefix(1)), timestamp: 0.145),
        ]
        let ended = engine.process(points: [], timestamp: 0.16)

        #expect(updates.prefix(2).allSatisfy { $0 == nil })
        #expect(updates.compactMap { $0 }.contains { $0.arbitration.summaryID == gesture.id })
        for update in liftUpdates {
            let motion = try #require(update?.motion)
            #expect(motion.delta.magnitude < 0.001)
            #expect(abs(motion.translation.x - 0.12) < 0.001)
        }
        #expect(ended?.arbitration.endedID == gesture.id)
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
                    with: GestureFrame(
                        sequence: UInt64(index + 1),
                        timestamp: frame.0,
                        contacts: frame.1
                    )
                )
            )
        }
        return vectors
    }

    private func contact(_ identifier: Int32, _ x: Double, _ y: Double) -> GestureFrameContact {
        GestureFrameContact(identifier: identifier, position: NormalizedPoint(x: x, y: y))
    }

    private func touch(_ identifier: Int32, _ x: Double, _ y: Double) -> TouchSample {
        TouchSample(identifier: identifier, x: x, y: y)
    }

    private func shifted(
        _ contacts: [GestureFrameContact],
        by offset: (Double, Double)
    ) -> [GestureFrameContact] {
        contacts.map {
            contact($0.identifier, $0.position.x + offset.0, $0.position.y + offset.1)
        }
    }

    private func rotated(_ contacts: [GestureFrameContact], by radians: Double) -> [GestureFrameContact] {
        let centerX = contacts.reduce(0) { $0 + $1.position.x } / Double(contacts.count)
        let centerY = contacts.reduce(0) { $0 + $1.position.y } / Double(contacts.count)
        return contacts.map {
            let x = $0.position.x - centerX
            let y = $0.position.y - centerY
            return contact(
                $0.identifier,
                centerX + x * cos(radians) - y * sin(radians),
                centerY + x * sin(radians) + y * cos(radians)
            )
        }
    }

    private func lPath(origin: NormalizedPoint, size: Double) -> [NormalizedPoint] {
        let steps = 8
        let across = (0...steps).map {
            NormalizedPoint(x: origin.x + size * Double($0) / Double(steps), y: origin.y)
        }
        let up = (1...steps).map {
            NormalizedPoint(x: origin.x + size, y: origin.y + size * Double($0) / Double(steps))
        }
        return across + up
    }
}

extension GestureArbitrationUpdate {
    fileprivate var summary: GestureCandidateSummary? {
        switch self {
        case let .committed(summary), let .changed(summary), let .ended(summary): summary
        case .possible, .cancelled, .ambiguous, .noMatch: nil
        }
    }

    fileprivate var summaryID: UUID? { summary?.id }

    fileprivate var committedID: UUID? {
        if case let .committed(summary) = self { return summary.id }
        return nil
    }

    fileprivate var endedID: UUID? {
        if case let .ended(summary) = self { return summary.id }
        return nil
    }
}
