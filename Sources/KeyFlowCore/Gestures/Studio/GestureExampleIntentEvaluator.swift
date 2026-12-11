import Foundation

public struct GestureExampleMetrics: Equatable, Sendable {
    public let frameCount: Int
    public let duration: TimeInterval
    public let fingerCount: Int
    public let translation: NormalizedVector
    public let maximumMovement: Double
    public let scaleDelta: Double
    public let rotationRadians: Double
    public let stationaryDuration: TimeInterval
    public let physicalClickDetected: Bool
    public let initialZone: GestureSurfaceZone
    public let currentZone: GestureSurfaceZone
    public let releaseOrder: [Int]
    public let shortestLiftGap: TimeInterval?
    /// Trackpad width ÷ height the example was recorded with.
    public let surfaceAspectRatio: Double

    /// Geometry is measured on the last frame with every finger down, so a
    /// natural staggered release does not read as movement or transform.
    /// Movement limits use the whole lifecycle, as the runtime does.
    public init(example: GestureRecordingExample) {
        let sample = example.finalFullContactSample ?? example.finalActiveSample ?? example.terminalSample
        frameCount = example.samples.count
        duration = example.duration
        fingerCount = example.fingerCount
        translation = sample?.translation ?? .zero
        maximumMovement = (example.finalActiveSample ?? sample)?.maximumContactMovement ?? 0
        scaleDelta = (sample?.scale ?? 1) - 1
        rotationRadians = sample?.rotationRadians ?? 0
        stationaryDuration = example.fullContactSamples.map(\.stationaryDuration).max() ?? 0
        physicalClickDetected = example.samples.contains { $0.physicalClickPhase == .down }
        initialZone = sample?.initialZone ?? .center
        currentZone = sample?.currentZone ?? .center
        releaseOrder = example.terminalSample?.releaseOrder ?? []
        shortestLiftGap = GestureContactLiftTiming(example: example).shortestGap
        surfaceAspectRatio = sample?.surfaceAspectRatio ?? GestureSurfaceAspect.square
    }

    /// `translation` in physical proportions, the space in which the runtime
    /// judges a swipe's direction.
    public var physicalTranslation: NormalizedVector {
        GestureSurfaceAspect.physical(translation, ratio: surfaceAspectRatio)
    }
}

public enum GestureExampleIntentIssue: Error, Equatable, Sendable {
    case incomplete
    case wrongFingerCount(expected: Int, actual: Int)
    case initialZoneMismatch(expected: GestureSurfaceZone, actual: GestureSurfaceZone)
    case tapDurationExceeded(maximum: TimeInterval, actual: TimeInterval)
    case movementExceeded(maximum: Double, actual: Double)
    case physicalClickMissing
    case holdTooShort(minimum: TimeInterval, actual: TimeInterval)
    case translationTooShort(minimum: Double, actual: Double)
    case directionMismatch(expected: GestureTranslationDirection, alignment: Double)
    case scaleTooSmall(minimum: Double, actual: Double)
    case scaleDirectionMismatch(expected: GestureScaleDirection, actual: Double)
    case rotationTooSmall(minimum: Double, actual: Double)
    case rotationDirectionMismatch(expected: GestureRotationDirection, actual: Double)
    case releaseOrderIncomplete(expectedCount: Int, actual: [Int])
    case liftsNotSeparated(minimumGap: TimeInterval, actual: TimeInterval)
    case shapePointCountTooSmall(minimum: Int, actual: Int)
    case shapeTravelTooShort(minimum: Double, actual: Double)
}

public struct GestureExampleIntentEvaluation: Equatable, Sendable {
    public let metrics: GestureExampleMetrics
    public let issue: GestureExampleIntentIssue?

    public var isAccepted: Bool { issue == nil }
}

public enum GestureExampleIntentEvaluator {
    public static func evaluate(
        _ example: GestureRecordingExample,
        intent: GestureRecordingIntent,
        expectedFingerCount: Int,
        requiredInitialZone: GestureSurfaceZone? = nil
    ) -> GestureExampleIntentEvaluation {
        let metrics = GestureExampleMetrics(example: example)
        let issue = issue(
            in: example,
            metrics: metrics,
            intent: intent,
            expectedFingerCount: expectedFingerCount,
            requiredInitialZone: requiredInitialZone
        )
        return GestureExampleIntentEvaluation(metrics: metrics, issue: issue)
    }

    private static func issue(
        in example: GestureRecordingExample,
        metrics: GestureExampleMetrics,
        intent: GestureRecordingIntent,
        expectedFingerCount: Int,
        requiredInitialZone: GestureSurfaceZone?
    ) -> GestureExampleIntentIssue? {
        guard let terminal = example.terminalSample, terminal.contactCount == 0,
            example.finalFullContactSample != nil
        else { return .incomplete }
        guard example.fingerCount == expectedFingerCount else {
            return .wrongFingerCount(expected: expectedFingerCount, actual: example.fingerCount)
        }
        if let requiredInitialZone, metrics.initialZone != requiredInitialZone {
            return .initialZoneMismatch(expected: requiredInitialZone, actual: metrics.initialZone)
        }

        switch intent {
        case .tap:
            if metrics.duration > 1.2 {
                return .tapDurationExceeded(maximum: 1.2, actual: metrics.duration)
            }
            if metrics.maximumMovement > 0.12 {
                return .movementExceeded(maximum: 0.12, actual: metrics.maximumMovement)
            }
        case .physicalClick:
            if !metrics.physicalClickDetected { return .physicalClickMissing }
            if metrics.maximumMovement > 0.12 {
                return .movementExceeded(maximum: 0.12, actual: metrics.maximumMovement)
            }
        case .hold:
            if metrics.stationaryDuration < 0.2 {
                return .holdTooShort(minimum: 0.2, actual: metrics.stationaryDuration)
            }
        case let .translation(direction):
            let distance = metrics.translation.magnitude
            if distance < 0.01 { return .translationTooShort(minimum: 0.01, actual: distance) }
            let alignment = direction.alignment(with: metrics.physicalTranslation)
            if alignment < 0.55 { return .directionMismatch(expected: direction, alignment: alignment) }
        case let .scale(direction):
            let magnitude = abs(metrics.scaleDelta)
            if magnitude < 0.04 { return .scaleTooSmall(minimum: 0.04, actual: magnitude) }
            let hasExpectedDirection = direction == .spread ? metrics.scaleDelta > 0 : metrics.scaleDelta < 0
            if !hasExpectedDirection {
                return .scaleDirectionMismatch(expected: direction, actual: metrics.scaleDelta)
            }
        case let .rotation(direction):
            let magnitude = abs(metrics.rotationRadians)
            if magnitude < 0.05 { return .rotationTooSmall(minimum: 0.05, actual: magnitude) }
            let hasExpectedDirection =
                direction == .counterclockwise ? metrics.rotationRadians > 0 : metrics.rotationRadians < 0
            if !hasExpectedDirection {
                return .rotationDirectionMismatch(expected: direction, actual: metrics.rotationRadians)
            }
        case .contactSequence:
            if metrics.releaseOrder.count != expectedFingerCount
                || Set(metrics.releaseOrder) != Set(1...expectedFingerCount)
            {
                return .releaseOrderIncomplete(
                    expectedCount: expectedFingerCount,
                    actual: metrics.releaseOrder
                )
            }
            // A simultaneous or naturally staggered release also reports a
            // complete order; only clearly separated lifts form a sequence.
            if !GestureContactLiftTiming(example: example).isSequential(fingerCount: expectedFingerCount) {
                return .liftsNotSeparated(
                    minimumGap: GestureContactLiftTiming.minimumSequentialLiftGap,
                    actual: metrics.shortestLiftGap ?? 0
                )
            }
        case .shape:
            let points = example.fullContactSamples.map(\.centroid)
            if points.count < GestureShapeTemplate.minimumPointCount {
                return .shapePointCountTooSmall(
                    minimum: GestureShapeTemplate.minimumPointCount,
                    actual: points.count
                )
            }
            let travel = centroidTravel(points)
            if travel < 0.005 { return .shapeTravelTooShort(minimum: 0.005, actual: travel) }
        }
        return nil
    }

    private static func centroidTravel(_ points: [NormalizedPoint]) -> Double {
        guard points.count > 1 else { return 0 }
        return zip(points, points.dropFirst()).reduce(0) { total, pair in
            total + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
        }
    }
}
