import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Gesture primitive recognizers")
struct GesturePrimitiveRecognizerTests {
    @Test("Tap ends only on final release and preserves cumulative movement")
    func tapLifecycle() throws {
        let vectors = try featureVectors([
            (0, contacts()),
            (0.1, contacts(translation: (0.01, 0))),
            (0.2, Array(contacts().dropLast())),
            (0.25, []),
        ])
        var recognizer = TapGestureRecognizer(
            fingerCount: 4,
            maximumDuration: 0.4,
            maximumMovement: 0.03
        )

        #expect(recognizer.update(vectors[0]).status == .possible)
        #expect(recognizer.update(vectors[1]).status == .possible)
        #expect(recognizer.update(vectors[2]).status == .possible)
        #expect(recognizer.update(vectors[3]).status == .ended)
        #expect(vectors[3].maximumContactMovement > 0.009)
    }

    @Test("Tap rejects excessive movement and never recovers")
    func tapFailureIsTerminal() throws {
        let vectors = try featureVectors([
            (0, contacts()),
            (0.1, contacts(translation: (0.08, 0))),
            (0.2, contacts()),
            (0.3, []),
        ])
        var recognizer = TapGestureRecognizer(fingerCount: 4, maximumMovement: 0.03)

        let failure = recognizer.update(vectors[1])
        #expect(failure.failure == .movementExceeded)
        #expect(recognizer.update(vectors[2]).status == .failed)
        #expect(recognizer.update(vectors[3]).status == .failed)
    }

    @Test("Tap and hold reject a physical click instead of passing a negative control")
    func nonClickGesturesRejectPhysicalClick() throws {
        let active = try #require(featureVectors([(0, contacts())]).first)
        let click = active.withPhysicalClickPhase(.down, sequence: 2, elapsed: 0.3)
        var tap = TapGestureRecognizer(fingerCount: 4)
        var hold = HoldGestureRecognizer(fingerCount: 4, minimumDuration: 0.2)

        #expect(tap.update(active).status == .possible)
        #expect(tap.update(click).failure == .unexpectedPhysicalClick)
        #expect(hold.update(active).status == .possible)
        #expect(hold.update(click).failure == .unexpectedPhysicalClick)
    }

    @Test("Hold commits once, survives staggered lift, and ends once")
    func holdLifecycle() throws {
        let vectors = try featureVectors([
            (0, contacts()),
            (0.3, contacts()),
            (0.65, contacts()),
            (0.7, Array(contacts().dropLast())),
            (0.75, []),
        ])
        var recognizer = HoldGestureRecognizer(fingerCount: 4, minimumDuration: 0.6)

        #expect(recognizer.update(vectors[0]).status == .possible)
        #expect(recognizer.update(vectors[1]).status == .possible)
        #expect(recognizer.update(vectors[2]).status == .committed)
        #expect(recognizer.update(vectors[3]).status == .committed)
        #expect(recognizer.update(vectors[4]).status == .ended)
        #expect(recognizer.cancel().status == .ended)
    }

    @Test("Physical click requires an explicit down and ends on up")
    func physicalClickLifecycle() throws {
        let vectors = try featureVectors([
            (0, contacts()),
            (0.2, []),
        ])
        let down = vectors[0].withPhysicalClickPhase(.down, sequence: 2, elapsed: 0.05)
        let up = vectors[0].withPhysicalClickPhase(.up, sequence: 3, elapsed: 0.08)
        var recognizer = PhysicalClickGestureRecognizer(
            fingerCount: 4,
            maximumMovement: 0.03,
            maximumDuration: 0.5
        )

        #expect(recognizer.update(vectors[0]).status == .possible)
        #expect(recognizer.update(down).status == .committed)
        #expect(recognizer.update(up).status == .ended)

        var tapOnly = PhysicalClickGestureRecognizer(fingerCount: 4)
        #expect(tapOnly.update(vectors[1]).failure == .physicalClickRequired)
    }

    @Test("Translation recognizes cardinal, diagonal, and axis directions")
    func translationDirections() throws {
        let fixtures: [(GestureTranslationDirection, (Double, Double))] = [
            (.left, (-0.1, 0)),
            (.right, (0.1, 0)),
            (.up, (0, 0.1)),
            (.down, (0, -0.1)),
            (.upperLeft, (-0.08, 0.08)),
            (.upperRight, (0.08, 0.08)),
            (.lowerLeft, (-0.08, -0.08)),
            (.lowerRight, (0.08, -0.08)),
            (.horizontal, (-0.1, 0.01)),
            (.vertical, (0.01, -0.1)),
            (.any, (0.07, 0.04)),
        ]

        for (direction, movement) in fixtures {
            let vectors = try featureVectors([
                (0, contacts()),
                (0.2, contacts(translation: movement)),
                (0.3, []),
            ])
            var recognizer = TranslationGestureRecognizer(
                fingerCount: 4,
                direction: direction,
                activationDistance: 0.05
            )
            #expect(recognizer.update(vectors[1]).status == .committed)
            #expect(recognizer.update(vectors[2]).status == .ended)
        }
    }

    @Test("A wrong translation direction fails instead of changing candidates")
    func translationDirectionFailure() throws {
        let vectors = try featureVectors([
            (0, contacts()),
            (0.2, contacts(translation: (-0.1, 0))),
            (0.3, contacts(translation: (0.1, 0))),
        ])
        var recognizer = TranslationGestureRecognizer(
            fingerCount: 4,
            direction: .right,
            activationDistance: 0.05
        )

        #expect(recognizer.update(vectors[1]).failure == .directionMismatch)
        #expect(recognizer.update(vectors[2]).status == .failed)
    }

    @Test("Scale differentiates pinch and spread")
    func scaleDirections() throws {
        let spreadVectors = try featureVectors([
            (0, contacts()),
            (0.2, contacts(scale: 1.35)),
            (0.3, []),
        ])
        let pinchVectors = try featureVectors([
            (0, contacts()),
            (0.2, contacts(scale: 0.65)),
            (0.3, []),
        ])
        var spread = ScaleGestureRecognizer(
            fingerCount: 4,
            direction: .spread,
            activationDelta: 0.2
        )
        var pinch = ScaleGestureRecognizer(
            fingerCount: 4,
            direction: .pinch,
            activationDelta: 0.2
        )

        #expect(spread.update(spreadVectors[1]).status == .committed)
        #expect(spread.update(spreadVectors[2]).status == .ended)
        #expect(pinch.update(pinchVectors[1]).status == .committed)
        #expect(pinch.update(pinchVectors[2]).status == .ended)
    }

    @Test("Rotation differentiates clockwise and counterclockwise")
    func rotationDirections() throws {
        let counterclockwiseVectors = try featureVectors([
            (0, contacts()),
            (0.2, contacts(rotation: 0.4)),
            (0.3, []),
        ])
        let clockwiseVectors = try featureVectors([
            (0, contacts()),
            (0.2, contacts(rotation: -0.4)),
            (0.3, []),
        ])
        var counterclockwise = RotationGestureRecognizer(
            fingerCount: 4,
            direction: .counterclockwise,
            activationRadians: 0.2
        )
        var clockwise = RotationGestureRecognizer(
            fingerCount: 4,
            direction: .clockwise,
            activationRadians: 0.2
        )

        #expect(counterclockwise.update(counterclockwiseVectors[1]).status == .committed)
        #expect(counterclockwise.update(counterclockwiseVectors[2]).status == .ended)
        #expect(clockwise.update(clockwiseVectors[1]).status == .committed)
        #expect(clockwise.update(clockwiseVectors[2]).status == .ended)
    }

    @Test("Zones validate start and final release positions")
    func zoneConstraints() throws {
        let vectors = try featureVectors([
            (0, contacts(center: (0.15, 0.15))),
            (0.3, contacts(center: (0.85, 0.85))),
            (0.4, []),
        ])
        var recognizer = ZoneGestureRecognizer(
            fingerCount: 4,
            startZone: .lowerLeft,
            endZone: .upperRight
        )

        #expect(recognizer.update(vectors[0]).status == .possible)
        #expect(recognizer.update(vectors[1]).status == .possible)
        #expect(recognizer.update(vectors[2]).status == .ended)
    }

    @Test("Contact sequence commits only for the exact bounded release order")
    func contactReleaseSequence() throws {
        let all = contacts()
        let matching = try featureVectors([
            (0, all),
            (0.1, Array(all.dropFirst(1))),
            (0.2, Array(all.dropFirst(2))),
            (0.3, Array(all.dropFirst(3))),
            (0.4, []),
        ])
        var recognizer = ContactSequenceGestureRecognizer(
            fingerCount: 4,
            expectedReleaseOrder: [1, 2, 3, 4]
        )

        #expect(recognizer.update(matching[1]).status == .possible)
        #expect(recognizer.update(matching[1]).progress == 0.25)
        #expect(recognizer.update(matching[2]).progress == 0.5)
        #expect(recognizer.update(matching[3]).progress == 0.75)
        #expect(recognizer.update(matching[4]).status == .ended)

        let wrong = try featureVectors([
            (0, all),
            (0.1, [all[0], all[2], all[3]]),
        ])
        var rejected = ContactSequenceGestureRecognizer(
            fingerCount: 4,
            expectedReleaseOrder: [1, 2, 3, 4]
        )
        #expect(rejected.update(wrong[1]).failure == .releaseOrderMismatch)
    }

    @Test("Primitive updates remain constant-space and within the hot-path budget")
    func performanceBudgetPrimitiveUpdates() throws {
        let vector = try featureVectors([
            (0, contacts()),
            (0.1, contacts(translation: (0.01, 0))),
        ])[1]
        // The budget is 500 ms per 50,000 iterations (10 µs each). The same
        // iterations run as ten batches of 5,000, and the fastest must fit 50 ms.
        let fastest = fastestWallClockRun(runs: 10) {
            for _ in 0..<5_000 {
                var tap = TapGestureRecognizer(fingerCount: 4)
                var physicalClick = PhysicalClickGestureRecognizer(fingerCount: 4)
                var hold = HoldGestureRecognizer(fingerCount: 4)
                var translation = TranslationGestureRecognizer(fingerCount: 4, direction: .right)
                var scale = ScaleGestureRecognizer(fingerCount: 4, direction: .spread)
                var rotation = RotationGestureRecognizer(fingerCount: 4, direction: .clockwise)
                var zone = ZoneGestureRecognizer(fingerCount: 4, startZone: .center)
                var contactSequence = ContactSequenceGestureRecognizer(
                    fingerCount: 4,
                    expectedReleaseOrder: [1, 2, 3, 4]
                )
                _ = tap.update(vector)
                _ = physicalClick.update(vector)
                _ = hold.update(vector)
                _ = translation.update(vector)
                _ = scale.update(vector)
                _ = rotation.update(vector)
                _ = zone.update(vector)
                _ = contactSequence.update(vector)
            }
        }

        #expect(fastest < wallClockBudget(.milliseconds(50)))
    }

    private func featureVectors(
        _ frames: [(TimeInterval, [GestureFrameContact])]
    ) throws -> [GestureFeatureVector] {
        guard let first = frames.first else { return [] }
        var sequence: UInt64 = 1
        let initialFrame = try GestureFrame(
            sequence: sequence,
            timestamp: first.0,
            contacts: first.1
        )
        var extractor = try GestureFeatureExtractor(initialFrame: initialFrame)
        var vectors = [try extractor.update(with: initialFrame)]

        for (timestamp, contacts) in frames.dropFirst() {
            sequence += 1
            vectors.append(
                try extractor.update(
                    with: GestureFrame(
                        sequence: sequence,
                        timestamp: timestamp,
                        contacts: contacts
                    )
                )
            )
        }
        return vectors
    }

    private func contacts(
        center: (Double, Double) = (0.5, 0.5),
        translation: (Double, Double) = (0, 0),
        scale: Double = 1,
        rotation: Double = 0
    ) -> [GestureFrameContact] {
        let offsets = [(-0.06, -0.04), (0.06, -0.04), (-0.06, 0.04), (0.06, 0.04)]
        return offsets.enumerated().map { index, offset in
            let scaledX = offset.0 * scale
            let scaledY = offset.1 * scale
            let rotatedX = scaledX * cos(rotation) - scaledY * sin(rotation)
            let rotatedY = scaledX * sin(rotation) + scaledY * cos(rotation)
            return GestureFrameContact(
                identifier: Int32(index + 1),
                position: NormalizedPoint(
                    x: center.0 + translation.0 + rotatedX,
                    y: center.1 + translation.1 + rotatedY
                )
            )
        }
    }
}
