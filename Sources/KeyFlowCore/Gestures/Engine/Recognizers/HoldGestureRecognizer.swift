import Foundation

public struct HoldGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    public let fingerCount: Int
    public let minimumDuration: TimeInterval
    public let maximumMovement: Double
    public let maximumDuration: TimeInterval
    public private(set) var status: GesturePrimitiveStatus = .possible

    private var failure: GesturePrimitiveFailure?

    public init(
        fingerCount: Int,
        minimumDuration: TimeInterval = 0.6,
        maximumMovement: Double = 0.025,
        maximumDuration: TimeInterval = 8
    ) {
        self.fingerCount = boundedFingerCount(fingerCount)
        self.minimumDuration = boundedDuration(minimumDuration, default: 0.6)
        self.maximumMovement = boundedUnit(maximumMovement, default: 0.025)
        self.maximumDuration = max(
            self.minimumDuration,
            boundedDuration(maximumDuration, default: 8)
        )
    }

    public mutating func update(
        _ features: GestureFeatureVector
    ) -> GesturePrimitiveEvaluation {
        if let retained = retainedTerminalEvaluation(failure: failure) { return retained }
        guard features.physicalClickPhase == .none else {
            return fail(.unexpectedPhysicalClick)
        }
        if features.contactCount == 0 {
            guard status == .committed else { return fail(.releasedBeforeCommit) }
            status = .ended
            return GesturePrimitiveEvaluation(status: .ended, progress: 1)
        }
        guard features.placementOrder.count == fingerCount else {
            return fail(
                .wrongFingerCount(expected: fingerCount, actual: features.placementOrder.count)
            )
        }
        guard features.maximumContactMovement <= maximumMovement else {
            return fail(.movementExceeded)
        }
        // A committed hold may wait for a more specific candidate past its own
        // maximum; only an uncommitted hold is bounded by it.
        if status == .committed {
            return GesturePrimitiveEvaluation(status: .committed, progress: 1)
        }
        guard features.contactCount == fingerCount else { return fail(.releasedBeforeCommit) }
        guard features.elapsed <= maximumDuration else { return fail(.durationExceeded) }
        let progress = features.elapsed / minimumDuration
        if progress >= 1 {
            status = .committed
            return GesturePrimitiveEvaluation(status: .committed, progress: 1)
        }
        return GesturePrimitiveEvaluation(status: .possible, progress: progress)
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
