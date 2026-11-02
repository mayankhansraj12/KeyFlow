import Foundation

public struct ContactSequenceGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    /// Shortest gap between two successive lifts that still counts as a
    /// deliberate sequence. Fingers released together reach the digitizer a
    /// few milliseconds apart (or in one frame) and must never match.
    public static let minimumReleaseInterval: TimeInterval = 0.05

    public let fingerCount: Int
    public let expectedReleaseOrder: [Int]
    public let maximumDuration: TimeInterval
    public private(set) var status: GesturePrimitiveStatus = .possible

    private var failure: GesturePrimitiveFailure?
    private var observedReleaseCount = 0
    private var lastReleaseElapsed: TimeInterval?
    private let isConfigurationValid: Bool

    public init(
        fingerCount: Int,
        expectedReleaseOrder: [Int],
        maximumDuration: TimeInterval = 3
    ) {
        let boundedCount = boundedFingerCount(fingerCount)
        self.fingerCount = boundedCount
        self.expectedReleaseOrder = expectedReleaseOrder
        self.maximumDuration = boundedDuration(maximumDuration, default: 3)
        isConfigurationValid = Self.isPermutation(
            expectedReleaseOrder,
            fingerCount: boundedCount
        )
    }

    public mutating func update(
        _ features: GestureFeatureVector
    ) -> GesturePrimitiveEvaluation {
        if let retained = retainedTerminalEvaluation(failure: failure) { return retained }
        guard isConfigurationValid else { return fail(.releaseOrderMismatch) }
        guard features.placementOrder.count == fingerCount else {
            return fail(
                .wrongFingerCount(
                    expected: fingerCount,
                    actual: features.placementOrder.count
                )
            )
        }
        guard features.elapsed <= maximumDuration else { return fail(.durationExceeded) }
        guard features.releaseOrder.count <= expectedReleaseOrder.count,
            zip(features.releaseOrder, expectedReleaseOrder).allSatisfy(==)
        else { return fail(.releaseOrderMismatch) }
        if features.releaseOrder.count > observedReleaseCount {
            guard features.releaseOrder.count == observedReleaseCount + 1 else {
                return fail(.simultaneousRelease)
            }
            if let lastReleaseElapsed,
                features.elapsed - lastReleaseElapsed < Self.minimumReleaseInterval
            {
                return fail(.simultaneousRelease)
            }
            observedReleaseCount = features.releaseOrder.count
            lastReleaseElapsed = features.elapsed
        }

        let progress = Double(features.releaseOrder.count) / Double(fingerCount)
        guard features.contactCount == 0 else {
            return GesturePrimitiveEvaluation(status: .possible, progress: progress)
        }
        guard features.releaseOrder == expectedReleaseOrder else {
            return fail(.releaseOrderMismatch)
        }
        status = .ended
        return GesturePrimitiveEvaluation(status: .ended, progress: 1)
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

    private static func isPermutation(
        _ order: [Int],
        fingerCount: Int
    ) -> Bool {
        order.count == fingerCount && Set(order) == Set(1...fingerCount)
    }
}
