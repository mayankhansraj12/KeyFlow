import Foundation

public enum GestureIntentInferenceError: Error, Equatable, Sendable {
    case incomplete
    case wrongFingerCount(expected: Int, actual: Int)
    case ambiguousMotion
}

public struct GestureIntentInferenceEvidence: Equatable, Sendable {
    public let duration: TimeInterval
    public let translation: NormalizedVector
    public let centroidTravel: Double
    public let pathStraightness: Double
    public let scaleDelta: Double
    public let rotationRadians: Double
    public let observedSequentialLift: Bool
}

public struct GestureIntentInferenceResult: Equatable, Sendable {
    public let intent: GestureRecordingIntent
    public let evidence: GestureIntentInferenceEvidence
}

/// Classifies one complete, bounded recording into the deterministic gesture
/// families supported by the runtime. This analysis runs only after release;
/// it never executes in the native touch callback.
///
/// Geometry comes only from frames where every selected finger was down:
/// lift frames describe the remaining contacts and would otherwise turn a
/// natural release into movement, scaling or rotation.
public enum GestureIntentInferrer {
    public static func infer(
        _ example: GestureRecordingExample,
        expectedFingerCount: Int
    ) throws -> GestureIntentInferenceResult {
        guard let terminal = example.terminalSample, terminal.contactCount == 0,
            let finalActive = example.finalActiveSample
        else { throw GestureIntentInferenceError.incomplete }
        guard example.fingerCount == expectedFingerCount else {
            throw GestureIntentInferenceError.wrongFingerCount(
                expected: expectedFingerCount,
                actual: example.fingerCount
            )
        }
        let fullContactSamples = example.fullContactSamples
        guard let finalFullContact = fullContactSamples.last else {
            throw GestureIntentInferenceError.incomplete
        }

        let points = fullContactSamples.map(\.centroid)
        let travel = centroidTravel(points)
        let translation = finalFullContact.translation
        let straightness = travel > 0 ? min(translation.magnitude / travel, 1) : 1
        let scaleDelta =
            fullContactSamples.max(by: {
                abs($0.scale - 1) < abs($1.scale - 1)
            }).map { $0.scale - 1 } ?? 0
        let rotation =
            fullContactSamples.max(by: {
                abs($0.rotationRadians) < abs($1.rotationRadians)
            })?.rotationRadians ?? 0
        let observedSequentialLift = GestureContactLiftTiming(example: example)
            .isSequential(fingerCount: expectedFingerCount)
        let evidence = GestureIntentInferenceEvidence(
            duration: example.duration,
            translation: translation,
            centroidTravel: travel,
            pathStraightness: straightness,
            scaleDelta: scaleDelta,
            rotationRadians: rotation,
            observedSequentialLift: observedSequentialLift
        )

        let intent: GestureRecordingIntent
        if example.samples.contains(where: { $0.contactCount > 0 && $0.physicalClickPhase == .down }) {
            intent = .physicalClick
        } else if observedSequentialLift {
            intent = .contactSequence
        } else if let transformIntent = dominantTransformIntent(
            scaleDelta: scaleDelta,
            rotation: rotation,
            centroidTravel: travel,
            translation: translation
        ) {
            intent = transformIntent
        } else if points.count >= GestureShapeTemplate.minimumPointCount,
            travel >= 0.02,
            straightness < 0.84
        {
            intent = .shape(isScaleInvariant: true, isRotationInvariant: false)
        } else if translation.magnitude >= 0.01 {
            // Distance is normalized, like the runtime's activation; direction
            // is read in physical proportions, as the runtime judges it.
            intent = .translation(
                inferredDirection(
                    for: GestureSurfaceAspect.physical(
                        translation,
                        ratio: finalFullContact.surfaceAspectRatio
                    )
                )
            )
        } else if finalActive.maximumContactMovement > 0.12 {
            throw GestureIntentInferenceError.ambiguousMotion
        } else if fullContactSamples.map(\.stationaryDuration).max() ?? 0 >= 0.35 {
            intent = .hold
        } else {
            intent = .tap
        }

        return GestureIntentInferenceResult(intent: intent, evidence: evidence)
    }

    private static func dominantTransformIntent(
        scaleDelta: Double,
        rotation: Double,
        centroidTravel: Double,
        translation: NormalizedVector
    ) -> GestureRecordingIntent? {
        let scaleStrength = abs(scaleDelta) / 0.04
        let rotationStrength = abs(rotation) / 0.05
        let groupStayedCentered = translation.magnitude < max(0.025, centroidTravel * 0.6)
        guard groupStayedCentered, max(scaleStrength, rotationStrength) >= 1 else { return nil }
        if scaleStrength >= rotationStrength {
            return .scale(scaleDelta >= 0 ? .spread : .pinch)
        }
        return .rotation(rotation >= 0 ? .counterclockwise : .clockwise)
    }

    private static func inferredDirection(
        for translation: NormalizedVector
    ) -> GestureTranslationDirection {
        let x = translation.x
        let y = translation.y
        let absoluteX = abs(x)
        let absoluteY = abs(y)
        if absoluteX > absoluteY * 1.75 { return x >= 0 ? .right : .left }
        if absoluteY > absoluteX * 1.75 { return y >= 0 ? .up : .down }
        switch (x >= 0, y >= 0) {
        case (true, true): return .upperRight
        case (false, true): return .upperLeft
        case (true, false): return .lowerRight
        case (false, false): return .lowerLeft
        }
    }

    private static func centroidTravel(_ points: [NormalizedPoint]) -> Double {
        guard points.count > 1 else { return 0 }
        return zip(points, points.dropFirst()).reduce(0) { total, pair in
            total + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
        }
    }
}
