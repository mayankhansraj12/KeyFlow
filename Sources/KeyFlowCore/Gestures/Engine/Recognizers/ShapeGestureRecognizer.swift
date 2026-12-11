import Foundation

public struct ShapeGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    public static let maximumCapturedPointCount = 64

    public let fingerCount: Int
    public let template: GestureShapeTemplate
    public let maximumDuration: TimeInterval
    public private(set) var status: GesturePrimitiveStatus = .possible

    private var path: [NormalizedPoint] = []
    private var failure: GesturePrimitiveFailure?

    var capturedPointCount: Int { path.count }

    public init(
        fingerCount: Int,
        template: GestureShapeTemplate,
        maximumDuration: TimeInterval = 4
    ) {
        self.fingerCount = boundedFingerCount(fingerCount)
        self.template = template
        self.maximumDuration = boundedDuration(maximumDuration, default: 4)
        path.reserveCapacity(Self.maximumCapturedPointCount)
    }

    public mutating func update(
        _ features: GestureFeatureVector
    ) -> GesturePrimitiveEvaluation {
        if let retained = retainedTerminalEvaluation(failure: failure) { return retained }
        guard features.placementOrder.count == fingerCount else {
            return fail(.wrongFingerCount(expected: fingerCount, actual: features.placementOrder.count))
        }
        guard features.elapsed <= maximumDuration else { return fail(.durationExceeded) }
        if features.contactCount == 0 {
            guard GestureShapeMatcher.matches(path: path, template: template) else {
                return fail(.shapeMismatch)
            }
            status = .ended
            return GesturePrimitiveEvaluation(status: .ended, progress: 1)
        }
        append(features.centroid)
        // An unfinished trace has no honest match percentage: the remaining
        // motion can turn it into a different shape. Evaluate once, on lift.
        return GesturePrimitiveEvaluation(status: .possible, progress: 0)
    }

    public mutating func cancel() -> GesturePrimitiveEvaluation {
        guard !status.isTerminal else {
            return retainedTerminalEvaluation(failure: failure) ?? .possible
        }
        status = .cancelled
        path.removeAll(keepingCapacity: false)
        return GesturePrimitiveEvaluation(status: .cancelled, progress: 0)
    }

    private mutating func append(_ point: NormalizedPoint) {
        if let last = path.last {
            let distance = hypot(point.x - last.x, point.y - last.y)
            guard distance >= 0.001 else { return }
        }
        if path.count == Self.maximumCapturedPointCount {
            path = path.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? $0.element : nil }
        }
        path.append(point)
    }

    private mutating func fail(_ reason: GesturePrimitiveFailure) -> GesturePrimitiveEvaluation {
        status = .failed
        failure = reason
        path.removeAll(keepingCapacity: false)
        return GesturePrimitiveEvaluation(status: .failed, progress: 0, failure: reason)
    }
}
