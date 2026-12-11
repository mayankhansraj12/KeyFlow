import Foundation

public enum GesturePrimitiveStatus: String, Codable, Equatable, Sendable {
    case possible
    case committed
    case ended
    case failed
    case cancelled

    public var isTerminal: Bool {
        self == .ended || self == .failed || self == .cancelled
    }
}

public enum GesturePrimitiveFailure: Equatable, Sendable {
    case wrongFingerCount(expected: Int, actual: Int)
    case durationExceeded
    case movementExceeded
    case directionMismatch
    case releasedBeforeCommit
    case scaleDirectionMismatch
    case rotationDirectionMismatch
    case startZoneMismatch
    case endZoneMismatch
    case shapeMismatch
    case releaseOrderMismatch
    case simultaneousRelease
    case physicalClickRequired
    case unexpectedPhysicalClick
    case stageCannotContinue(index: Int)
}

public struct GesturePrimitiveEvaluation: Equatable, Sendable {
    public let status: GesturePrimitiveStatus
    public let progress: Double
    public let failure: GesturePrimitiveFailure?

    public init(
        status: GesturePrimitiveStatus,
        progress: Double,
        failure: GesturePrimitiveFailure? = nil
    ) {
        self.status = status
        self.progress = min(max(progress.isFinite ? progress : 0, 0), 1)
        self.failure = failure
    }

    public static let possible = GesturePrimitiveEvaluation(status: .possible, progress: 0)
}

protocol GesturePrimitiveRecognizing {
    var status: GesturePrimitiveStatus { get }
    mutating func update(_ features: GestureFeatureVector) -> GesturePrimitiveEvaluation
    mutating func cancel() -> GesturePrimitiveEvaluation
}

extension GesturePrimitiveRecognizing {
    func retainedTerminalEvaluation(
        failure: GesturePrimitiveFailure? = nil
    ) -> GesturePrimitiveEvaluation? {
        guard status.isTerminal else { return nil }
        return GesturePrimitiveEvaluation(
            status: status,
            progress: status == .ended ? 1 : 0,
            failure: failure
        )
    }
}

func boundedFingerCount(_ count: Int) -> Int {
    min(max(count, GestureFrame.minimumContactCount), GestureFrame.maximumContactCount)
}

func boundedDuration(_ duration: TimeInterval, default defaultValue: TimeInterval) -> TimeInterval {
    guard duration.isFinite else { return defaultValue }
    return min(max(duration, 0.05), 10)
}

func boundedUnit(_ value: Double, default defaultValue: Double) -> Double {
    guard value.isFinite else { return defaultValue }
    return min(max(value, 0.000_1), 1)
}
