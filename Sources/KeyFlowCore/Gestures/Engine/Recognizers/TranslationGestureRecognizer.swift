import Foundation

public enum GestureTranslationDirection: String, Codable, CaseIterable, Sendable {
    case left
    case right
    case up
    case down
    case upperLeft
    case upperRight
    case lowerLeft
    case lowerRight
    case horizontal
    case vertical
    case any

    public func alignment(with vector: NormalizedVector) -> Double {
        let magnitude = vector.magnitude
        guard magnitude > 0 else { return 0 }
        let x = vector.x / magnitude
        let y = vector.y / magnitude
        return switch self {
        case .left: -x
        case .right: x
        case .up: y
        case .down: -y
        case .upperLeft: (-x + y) / sqrt(2)
        case .upperRight: (x + y) / sqrt(2)
        case .lowerLeft: (-x - y) / sqrt(2)
        case .lowerRight: (x - y) / sqrt(2)
        case .horizontal: abs(x)
        case .vertical: abs(y)
        case .any: 1
        }
    }

    public func projectedComponent(of vector: NormalizedVector) -> Double {
        switch self {
        case .left: -vector.x
        case .right, .horizontal: vector.x
        case .up, .vertical: vector.y
        case .down: -vector.y
        case .upperLeft: (-vector.x + vector.y) / sqrt(2)
        case .upperRight: (vector.x + vector.y) / sqrt(2)
        case .lowerLeft: (-vector.x - vector.y) / sqrt(2)
        case .lowerRight: (vector.x - vector.y) / sqrt(2)
        case .any: vector.magnitude
        }
    }
}

public struct TranslationGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    public let fingerCount: Int
    public let direction: GestureTranslationDirection
    public let activationDistance: Double
    public let minimumDirectionalAlignment: Double
    public let maximumDuration: TimeInterval
    public private(set) var status: GesturePrimitiveStatus = .possible

    private var failure: GesturePrimitiveFailure?

    public init(
        fingerCount: Int,
        direction: GestureTranslationDirection,
        activationDistance: Double = 0.03,
        minimumDirectionalAlignment: Double = 0.82,
        maximumDuration: TimeInterval = 2
    ) {
        self.fingerCount = boundedFingerCount(fingerCount)
        self.direction = direction
        self.activationDistance = boundedUnit(activationDistance, default: 0.03)
        self.minimumDirectionalAlignment = min(
            max(minimumDirectionalAlignment.isFinite ? minimumDirectionalAlignment : 0.82, 0.5),
            1
        )
        self.maximumDuration = boundedDuration(maximumDuration, default: 2)
    }

    public mutating func update(
        _ features: GestureFeatureVector
    ) -> GesturePrimitiveEvaluation {
        if let retained = retainedTerminalEvaluation(failure: failure) { return retained }
        guard features.placementOrder.count == fingerCount else {
            return fail(
                .wrongFingerCount(expected: fingerCount, actual: features.placementOrder.count)
            )
        }
        if features.contactCount == 0 {
            guard status == .committed else { return fail(.releasedBeforeCommit) }
            status = .ended
            return GesturePrimitiveEvaluation(status: .ended, progress: 1)
        }
        if status == .committed {
            return GesturePrimitiveEvaluation(status: .committed, progress: 1)
        }
        // Activation needs every finger down: once a contact lifts, the
        // remaining motion belongs to the release, not to a new gesture.
        guard features.contactCount == fingerCount else { return fail(.releasedBeforeCommit) }
        guard features.elapsed <= maximumDuration else { return fail(.durationExceeded) }

        let distance = features.translation.magnitude
        let progress = distance / activationDistance
        guard distance >= activationDistance else {
            return GesturePrimitiveEvaluation(status: .possible, progress: progress)
        }
        // Distance stays in normalized units; direction is judged in physical
        // proportions so a diagonal means the same angle on any surface.
        guard direction.alignment(with: features.physicalTranslation) >= minimumDirectionalAlignment
        else { return fail(.directionMismatch) }
        status = .committed
        return GesturePrimitiveEvaluation(status: .committed, progress: 1)
    }

    public mutating func cancel() -> GesturePrimitiveEvaluation {
        guard !status.isTerminal else {
            return retainedTerminalEvaluation(failure: failure) ?? .possible
        }
        status = .cancelled
        return GesturePrimitiveEvaluation(status: .cancelled, progress: 0)
    }

    private mutating func fail(_ reason: GesturePrimitiveFailure) -> GesturePrimitiveEvaluation {
        status = .failed
        failure = reason
        return GesturePrimitiveEvaluation(status: .failed, progress: 0, failure: reason)
    }
}
