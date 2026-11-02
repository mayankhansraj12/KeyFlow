import Foundation

public struct ZoneGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    public let fingerCount: Int
    public let startZone: GestureSurfaceZone?
    public let endZone: GestureSurfaceZone?
    public private(set) var status: GesturePrimitiveStatus = .possible

    private var validatedStart = false
    private var failure: GesturePrimitiveFailure?

    public init(
        fingerCount: Int,
        startZone: GestureSurfaceZone? = nil,
        endZone: GestureSurfaceZone? = nil
    ) {
        self.fingerCount = boundedFingerCount(fingerCount)
        self.startZone = startZone
        self.endZone = endZone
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
        if !validatedStart {
            guard startZone == nil || features.initialZone == startZone else {
                return fail(.startZoneMismatch)
            }
            validatedStart = true
            if endZone == nil { status = .committed }
        }
        if features.contactCount == 0 {
            guard endZone == nil || features.currentZone == endZone else {
                return fail(.endZoneMismatch)
            }
            status = .ended
            return GesturePrimitiveEvaluation(status: .ended, progress: 1)
        }
        return GesturePrimitiveEvaluation(
            status: status,
            progress: endZone == nil ? 1 : 0.5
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
