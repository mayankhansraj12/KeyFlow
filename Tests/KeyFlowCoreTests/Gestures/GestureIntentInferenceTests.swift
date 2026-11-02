import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Capture-first gesture intent inference")
struct GestureIntentInferenceTests {
    @Test("Straight and diagonal paths infer their recorded direction")
    func translationDirections() throws {
        let right = try GestureIntentInferrer.infer(
            example(points: [(0.5, 0.5), (0.55, 0.5), (0.61, 0.5)]),
            expectedFingerCount: 4
        )
        let diagonal = try GestureIntentInferrer.infer(
            example(points: [(0.5, 0.5), (0.54, 0.54), (0.59, 0.59)]),
            expectedFingerCount: 4
        )

        #expect(right.intent == .translation(.right))
        #expect(diagonal.intent == .translation(.upperRight))
    }

    @Test("A non-linear recorded trajectory becomes a custom shape")
    func shape() throws {
        let points = (0..<16).map { index in
            let angle = Double(index) / 15 * .pi * 1.5
            return (0.5 + cos(angle) * 0.08, 0.5 + sin(angle) * 0.08)
        }

        let result = try GestureIntentInferrer.infer(
            example(points: points),
            expectedFingerCount: 4
        )

        #expect(result.intent == .shape(isScaleInvariant: true, isRotationInvariant: false))
        #expect(result.evidence.pathStraightness < 0.84)
    }

    @Test("Scale and rotation are inferred from centered finger transforms")
    func transforms() throws {
        let pinch = try GestureIntentInferrer.infer(
            example(points: [(0.5, 0.5), (0.5, 0.5), (0.5, 0.5)], scales: [1, 0.9, 0.78]),
            expectedFingerCount: 4
        )
        let rotation = try GestureIntentInferrer.infer(
            example(
                points: [(0.5, 0.5), (0.5, 0.5), (0.5, 0.5)],
                rotations: [0, -0.12, -0.28]
            ),
            expectedFingerCount: 4
        )

        #expect(pinch.intent == .scale(.pinch))
        #expect(rotation.intent == .rotation(.clockwise))
    }

    @Test("Contact lifecycle distinguishes tap, hold, click, and sequential lift")
    func contactLifecycle() throws {
        let tap = try GestureIntentInferrer.infer(
            example(points: [(0.5, 0.5), (0.5, 0.5)]),
            expectedFingerCount: 4
        )
        let hold = try GestureIntentInferrer.infer(
            example(points: [(0.5, 0.5), (0.5, 0.5)], stationaryDuration: 0.6),
            expectedFingerCount: 4
        )
        let click = try GestureIntentInferrer.infer(
            example(points: [(0.5, 0.5), (0.5, 0.5)], click: true),
            expectedFingerCount: 4
        )
        let sequence = try GestureIntentInferrer.infer(
            example(
                points: [(0.5, 0.5), (0.5, 0.5)],
                sequentialLiftGap: 0.15,
                releaseOrder: [1, 3, 2, 4]
            ),
            expectedFingerCount: 4
        )

        #expect(tap.intent == .tap)
        #expect(hold.intent == .hold)
        #expect(click.intent == .physicalClick)
        #expect(sequence.intent == .contactSequence)
    }

    private func example(
        points: [(Double, Double)],
        scales: [Double] = [],
        rotations: [Double] = [],
        stationaryDuration: TimeInterval = 0,
        click: Bool = false,
        sequentialLiftGap: TimeInterval? = nil,
        releaseOrder: [Int] = [1, 2, 3, 4]
    ) -> GestureRecordingExample {
        let origin = points.first ?? (0.5, 0.5)
        var samples = points.enumerated().map { index, point in
            recordedFeature(
                sequence: UInt64(index + 1),
                elapsed: Double(index) * 0.1,
                contactCount: 4,
                origin: origin,
                point: point,
                scale: scales.indices.contains(index) ? scales[index] : 1,
                rotation: rotations.indices.contains(index) ? rotations[index] : 0,
                stationaryDuration: stationaryDuration,
                clickPhase: click && index == 1 ? .down : .none
            )
        }
        if let sequentialLiftGap {
            // One contact lifts per frame, the last one on the release frame.
            for liftCount in 1...3 {
                samples.append(
                    recordedFeature(
                        sequence: UInt64(samples.count + 1),
                        elapsed: Double(points.count) * 0.1 + Double(liftCount - 1) * sequentialLiftGap,
                        contactCount: 4 - liftCount,
                        origin: origin,
                        point: points.last ?? origin,
                        releaseOrder: Array(releaseOrder.prefix(liftCount))
                    )
                )
            }
        }
        let releaseElapsed =
            sequentialLiftGap.map { Double(points.count) * 0.1 + 3 * $0 }
            ?? max(Double(samples.count) * 0.1, stationaryDuration)
        samples.append(
            recordedFeature(
                sequence: UInt64(samples.count + 1),
                elapsed: releaseElapsed,
                contactCount: 0,
                origin: origin,
                point: points.last ?? origin,
                releaseOrder: releaseOrder
            )
        )
        return GestureRecordingExample(fingerCount: 4, samples: samples)
    }

    private func recordedFeature(
        sequence: UInt64,
        elapsed: TimeInterval,
        contactCount: Int,
        origin: (Double, Double),
        point: (Double, Double),
        scale: Double = 1,
        rotation: Double = 0,
        stationaryDuration: TimeInterval = 0,
        releaseOrder: [Int] = [],
        clickPhase: GesturePhysicalClickPhase = .none
    ) -> GestureRecordedFeature {
        let centroid = NormalizedPoint(x: point.0, y: point.1)
        let translation = NormalizedVector(x: point.0 - origin.0, y: point.1 - origin.1)
        return GestureRecordedFeature(
            GestureFeatureVector(
                sequence: sequence,
                elapsed: elapsed,
                contactCount: contactCount,
                identityStayedStable: true,
                centroid: centroid,
                translation: translation,
                centroidDelta: .zero,
                centroidVelocity: .zero,
                maximumContactMovement: translation.magnitude,
                spread: contactCount == 0 ? 0 : scale,
                scale: scale,
                rotationRadians: rotation,
                bounds: NormalizedBounds(minimum: centroid, maximum: centroid),
                principalAxis: .stationary,
                initialZone: .center,
                currentZone: .center,
                placementOrder: [1, 2, 3, 4],
                releaseOrder: releaseOrder,
                stationaryDuration: stationaryDuration,
                physicalClickPhase: clickPhase
            )
        )
    }
}
