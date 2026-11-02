import Foundation

public struct PhysicalClickGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    public let fingerCount: Int
    public let maximumMovement: Double
    public let maximumDuration: TimeInterval
    public private(set) var status: GesturePrimitiveStatus = .possible

    private var failure: GesturePrimitiveFailure?

    /// The defaults apply only to direct construction. Compiled gestures always
    /// pass their stage's stored `maximumDuration` (whose own default is also
    /// 2 s) and learned movement, so these values never reach the runtime.
    public init(
        fingerCount: Int,
        maximumMovement: Double = 0.05,
        maximumDuration: TimeInterval = 2
    ) {
        self.fingerCount = boundedFingerCount(fingerCount)
        self.maximumMovement = boundedUnit(maximumMovement, default: 0.05)
        self.maximumDuration = boundedDuration(maximumDuration, default: 2)
    }

    public mutating func update(
        _ features: GestureFeatureVector
    ) -> GesturePrimitiveEvaluation {
        if let retained = retainedTerminalEvaluation(failure: failure) { return retained }
        guard features.placementOrder.count == fingerCount else {
            return fail(
                .wrongFingerCount(
                    expected: fingerCount,
                    actual: features.placementOrder.count
                )
            )
        }
        guard features.elapsed <= maximumDuration else { return fail(.durationExceeded) }
        guard features.maximumContactMovement <= maximumMovement else {
            return fail(.movementExceeded)
        }

        switch features.physicalClickPhase {
        case .down:
            status = .committed
            return GesturePrimitiveEvaluation(status: .committed, progress: 1)
        case .up:
            guard status == .committed else { return fail(.physicalClickRequired) }
            status = .ended
            return GesturePrimitiveEvaluation(status: .ended, progress: 1)
        case .none:
            if features.contactCount == 0 {
                guard status == .committed else { return fail(.physicalClickRequired) }
                status = .ended
                return GesturePrimitiveEvaluation(status: .ended, progress: 1)
            }
            return GesturePrimitiveEvaluation(status: status, progress: status == .committed ? 1 : 0)
        }
    }

    public mutating func cancel() -> GesturePrimitiveEvaluation {
        guard !status.isTerminal else {
            return retainedTerminalEvaluation(failure: failure) ?? .possible
        }
        status = .cancelled
        return GesturePrimitiveEvaluation(status: .cancelled, progress: 0)
    }

    private mutating func fail(
        _ reason: GesturePrimitiveFailure
    ) -> GesturePrimitiveEvaluation {
        status = .failed
        failure = reason
        return GesturePrimitiveEvaluation(status: .failed, progress: 0, failure: reason)
    }
}
