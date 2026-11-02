import Foundation

public enum GestureRotationDirection: String, Codable, CaseIterable, Sendable {
    case clockwise
    case counterclockwise
}

public struct RotationGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    public let fingerCount: Int
    public let direction: GestureRotationDirection
    public let activationRadians: Double
    public let maximumDuration: TimeInterval
    public private(set) var status: GesturePrimitiveStatus = .possible

    private var failure: GesturePrimitiveFailure?

    public init(
        fingerCount: Int,
        direction: GestureRotationDirection,
        activationRadians: Double = 0.22,
        maximumDuration: TimeInterval = 2
    ) {
        self.fingerCount = boundedFingerCount(fingerCount)
        self.direction = direction
        self.activationRadians = min(
            max(activationRadians.isFinite ? activationRadians : 0.22, 0.05),
            .pi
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

        let signedRotation = features.rotationRadians
        let directionalRotation = direction == .counterclockwise ? signedRotation : -signedRotation
        if abs(signedRotation) >= activationRadians, directionalRotation <= 0 {
            return fail(.rotationDirectionMismatch)
        }
        let progress = directionalRotation / activationRadians
        guard progress >= 1 else {
            return GesturePrimitiveEvaluation(status: .possible, progress: max(progress, 0))
        }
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
