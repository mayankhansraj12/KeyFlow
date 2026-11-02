import Foundation

public struct TapGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    public let fingerCount: Int
    public let maximumDuration: TimeInterval
    public let maximumMovement: Double
    public private(set) var status: GesturePrimitiveStatus = .possible

    private var failure: GesturePrimitiveFailure?

    public init(
        fingerCount: Int,
        maximumDuration: TimeInterval = 0.55,
        maximumMovement: Double = 0.05
    ) {
        self.fingerCount = boundedFingerCount(fingerCount)
        self.maximumDuration = boundedDuration(maximumDuration, default: 0.55)
        self.maximumMovement = boundedUnit(maximumMovement, default: 0.05)
    }

    public mutating func update(
        _ features: GestureFeatureVector
    ) -> GesturePrimitiveEvaluation {
        if let retained = retainedTerminalEvaluation(failure: failure) { return retained }
        guard features.physicalClickPhase == .none else {
            return fail(.unexpectedPhysicalClick)
        }
        if features.placementOrder.count != fingerCount {
            return fail(
                .wrongFingerCount(expected: fingerCount, actual: features.placementOrder.count)
            )
        }
        guard features.maximumContactMovement <= maximumMovement else {
            return fail(.movementExceeded)
        }
        guard features.elapsed <= maximumDuration else {
            return fail(.durationExceeded)
        }
        if features.contactCount == 0 {
            status = .ended
            return GesturePrimitiveEvaluation(status: .ended, progress: 1)
        }
        return GesturePrimitiveEvaluation(
            status: .possible,
            progress: max(
                features.elapsed / maximumDuration,
                features.maximumContactMovement / maximumMovement
            )
        )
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
