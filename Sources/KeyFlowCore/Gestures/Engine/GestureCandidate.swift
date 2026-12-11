import Foundation

public struct GestureCandidateSummary: Equatable, Sendable {
    public let id: UUID
    public let displayName: String
    public let status: GesturePrimitiveStatus
    public let progress: Double
    public let specificity: Int
}

struct GestureCandidate: Sendable {
    let gesture: CompiledGesture
    private var recognizer: GestureCandidateRecognizer
    private(set) var evaluation = GesturePrimitiveEvaluation.possible

    init(gesture: CompiledGesture, fingerCount: Int) {
        self.gesture = gesture
        recognizer = GestureCandidateRecognizer(
            gesture: gesture,
            fingerCount: fingerCount
        )
    }

    var isSurviving: Bool {
        evaluation.status != .failed && evaluation.status != .cancelled
    }

    var summary: GestureCandidateSummary {
        GestureCandidateSummary(
            id: gesture.id,
            displayName: gesture.displayName,
            status: evaluation.status,
            progress: evaluation.progress,
            specificity: gesture.specificity
        )
    }

    mutating func update(_ features: GestureFeatureVector) -> GesturePrimitiveEvaluation {
        evaluation = recognizer.update(features)
        return evaluation
    }

    mutating func cancel() {
        evaluation = recognizer.cancel()
    }
}

private enum GestureCandidateRecognizer: Sendable {
    case primitive(GesturePrimitiveRunner)
    case compound(CompoundGestureRecognizer)

    init(gesture: CompiledGesture, fingerCount: Int) {
        if gesture.stages.count == 1 {
            self = .primitive(
                GesturePrimitiveRunner(
                    primitive: gesture.primitive,
                    fingerCount: fingerCount
                )
            )
        } else {
            self = .compound(
                CompoundGestureRecognizer(
                    fingerCount: fingerCount,
                    stages: gesture.stages
                )
            )
        }
    }

    mutating func update(_ features: GestureFeatureVector) -> GesturePrimitiveEvaluation {
        switch self {
        case var .primitive(recognizer):
            let evaluation = recognizer.update(features)
            self = .primitive(recognizer)
            return evaluation
        case var .compound(recognizer):
            let evaluation = recognizer.update(features)
            self = .compound(recognizer)
            return evaluation
        }
    }

    mutating func cancel() -> GesturePrimitiveEvaluation {
        switch self {
        case var .primitive(recognizer):
            let evaluation = recognizer.cancel()
            self = .primitive(recognizer)
            return evaluation
        case var .compound(recognizer):
            let evaluation = recognizer.cancel()
            self = .compound(recognizer)
            return evaluation
        }
    }
}

enum GesturePrimitiveRunner: Sendable {
    case tap(TapGestureRecognizer)
    case physicalClick(PhysicalClickGestureRecognizer)
    case hold(HoldGestureRecognizer)
    case translation(TranslationGestureRecognizer)
    case scale(ScaleGestureRecognizer)
    case rotation(RotationGestureRecognizer)
    case zone(ZoneGestureRecognizer)
    case contactSequence(ContactSequenceGestureRecognizer)
    case shape(ShapeGestureRecognizer)

    init(primitive: CompiledGesturePrimitive, fingerCount: Int) {
        switch primitive {
        case let .tap(duration, movement):
            self = .tap(
                TapGestureRecognizer(
                    fingerCount: fingerCount,
                    maximumDuration: duration,
                    maximumMovement: movement
                )
            )
        case let .physicalClick(duration, movement):
            self = .physicalClick(
                PhysicalClickGestureRecognizer(
                    fingerCount: fingerCount,
                    maximumMovement: movement,
                    maximumDuration: duration
                )
            )
        case let .hold(duration, movement, maximumDuration):
            self = .hold(
                HoldGestureRecognizer(
                    fingerCount: fingerCount,
                    minimumDuration: duration,
                    maximumMovement: movement,
                    maximumDuration: maximumDuration
                )
            )
        case let .translation(direction, distance, alignment, duration):
            self = .translation(
                TranslationGestureRecognizer(
                    fingerCount: fingerCount,
                    direction: direction,
                    activationDistance: distance,
                    minimumDirectionalAlignment: alignment,
                    maximumDuration: duration
                )
            )
        case let .scale(direction, delta, duration):
            self = .scale(
                ScaleGestureRecognizer(
                    fingerCount: fingerCount,
                    direction: direction,
                    activationDelta: delta,
                    maximumDuration: duration
                )
            )
        case let .rotation(direction, radians, duration):
            self = .rotation(
                RotationGestureRecognizer(
                    fingerCount: fingerCount,
                    direction: direction,
                    activationRadians: radians,
                    maximumDuration: duration
                )
            )
        case let .zone(start, end):
            self = .zone(
                ZoneGestureRecognizer(
                    fingerCount: fingerCount,
                    startZone: start,
                    endZone: end
                )
            )
        case let .contactSequence(releaseOrder, duration):
            self = .contactSequence(
                ContactSequenceGestureRecognizer(
                    fingerCount: fingerCount,
                    expectedReleaseOrder: releaseOrder,
                    maximumDuration: duration
                )
            )
        case let .shape(template, duration):
            self = .shape(
                ShapeGestureRecognizer(
                    fingerCount: fingerCount,
                    template: template,
                    maximumDuration: duration
                )
            )
        }
    }

    mutating func update(_ features: GestureFeatureVector) -> GesturePrimitiveEvaluation {
        if features.physicalClickPhase != .none {
            if case .physicalClick = self {
                // The click recognizer owns this external event.
            } else {
                _ = cancel()
                return GesturePrimitiveEvaluation(
                    status: .failed,
                    progress: 0,
                    failure: .unexpectedPhysicalClick
                )
            }
        }
        switch self {
        case var .tap(recognizer):
            let evaluation = recognizer.update(features)
            self = .tap(recognizer)
            return evaluation
        case var .physicalClick(recognizer):
            let evaluation = recognizer.update(features)
            self = .physicalClick(recognizer)
            return evaluation
        case var .hold(recognizer):
            let evaluation = recognizer.update(features)
            self = .hold(recognizer)
            return evaluation
        case var .translation(recognizer):
            let evaluation = recognizer.update(features)
            self = .translation(recognizer)
            return evaluation
        case var .scale(recognizer):
            let evaluation = recognizer.update(features)
            self = .scale(recognizer)
            return evaluation
        case var .rotation(recognizer):
            let evaluation = recognizer.update(features)
            self = .rotation(recognizer)
            return evaluation
        case var .zone(recognizer):
            let evaluation = recognizer.update(features)
            self = .zone(recognizer)
            return evaluation
        case var .contactSequence(recognizer):
            let evaluation = recognizer.update(features)
            self = .contactSequence(recognizer)
            return evaluation
        case var .shape(recognizer):
            let evaluation = recognizer.update(features)
            self = .shape(recognizer)
            return evaluation
        }
    }

    mutating func cancel() -> GesturePrimitiveEvaluation {
        switch self {
        case var .tap(recognizer):
            let evaluation = recognizer.cancel()
            self = .tap(recognizer)
            return evaluation
        case var .physicalClick(recognizer):
            let evaluation = recognizer.cancel()
            self = .physicalClick(recognizer)
            return evaluation
        case var .hold(recognizer):
            let evaluation = recognizer.cancel()
            self = .hold(recognizer)
            return evaluation
        case var .translation(recognizer):
            let evaluation = recognizer.cancel()
            self = .translation(recognizer)
            return evaluation
        case var .scale(recognizer):
            let evaluation = recognizer.cancel()
            self = .scale(recognizer)
            return evaluation
        case var .rotation(recognizer):
            let evaluation = recognizer.cancel()
            self = .rotation(recognizer)
            return evaluation
        case var .zone(recognizer):
            let evaluation = recognizer.cancel()
            self = .zone(recognizer)
            return evaluation
        case var .contactSequence(recognizer):
            let evaluation = recognizer.cancel()
            self = .contactSequence(recognizer)
            return evaluation
        case var .shape(recognizer):
            let evaluation = recognizer.cancel()
            self = .shape(recognizer)
            return evaluation
        }
    }
}
