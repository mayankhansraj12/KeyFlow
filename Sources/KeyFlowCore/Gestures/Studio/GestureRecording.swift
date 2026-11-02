import Foundation

public struct GestureRecordedFeature: Equatable, Sendable {
    public let sequence: UInt64
    public let elapsed: TimeInterval
    public let contactCount: Int
    public let fingerCount: Int
    public let centroid: NormalizedPoint
    public let translation: NormalizedVector
    public let centroidDelta: NormalizedVector
    public let centroidVelocity: NormalizedVector
    public let maximumContactMovement: Double
    public let spread: Double
    public let scale: Double
    public let rotationRadians: Double
    public let bounds: NormalizedBounds
    public let principalAxis: GesturePrincipalAxis
    public let initialZone: GestureSurfaceZone
    public let currentZone: GestureSurfaceZone
    public let placementOrder: [Int]
    public let releaseOrder: [Int]
    public let stationaryDuration: TimeInterval
    public let physicalClickPhase: GesturePhysicalClickPhase
    /// Trackpad width ÷ height the features were measured with, so derived
    /// shape templates match the runtime's aspect-aware geometry.
    public let surfaceAspectRatio: Double

    public init(_ features: GestureFeatureVector) {
        sequence = features.sequence
        elapsed = features.elapsed
        contactCount = features.contactCount
        fingerCount = features.placementOrder.count
        centroid = features.centroid
        translation = features.translation
        centroidDelta = features.centroidDelta
        centroidVelocity = features.centroidVelocity
        maximumContactMovement = features.maximumContactMovement
        spread = features.spread
        scale = features.scale
        rotationRadians = features.rotationRadians
        bounds = features.bounds
        principalAxis = features.principalAxis
        initialZone = features.initialZone
        currentZone = features.currentZone
        placementOrder = features.placementOrder
        releaseOrder = features.releaseOrder
        stationaryDuration = features.stationaryDuration
        physicalClickPhase = features.physicalClickPhase
        surfaceAspectRatio = features.surfaceAspectRatio
    }

    public var featureVector: GestureFeatureVector {
        return GestureFeatureVector(
            sequence: sequence,
            elapsed: elapsed,
            contactCount: contactCount,
            identityStayedStable: true,
            centroid: centroid,
            translation: translation,
            centroidDelta: centroidDelta,
            centroidVelocity: centroidVelocity,
            maximumContactMovement: maximumContactMovement,
            spread: spread,
            scale: scale,
            rotationRadians: rotationRadians,
            bounds: bounds,
            principalAxis: principalAxis,
            initialZone: initialZone,
            currentZone: currentZone,
            placementOrder: placementOrder,
            releaseOrder: releaseOrder,
            stationaryDuration: stationaryDuration,
            physicalClickPhase: physicalClickPhase,
            surfaceAspectRatio: surfaceAspectRatio
        )
    }
}

public struct GestureRecordingExample: Equatable, Sendable {
    public let id: UUID
    public let fingerCount: Int
    public let samples: [GestureRecordedFeature]

    public init(id: UUID = UUID(), fingerCount: Int, samples: [GestureRecordedFeature]) {
        self.id = id
        self.fingerCount = fingerCount
        self.samples = samples
    }

    public var duration: TimeInterval { samples.last?.elapsed ?? 0 }
    public var terminalSample: GestureRecordedFeature? { samples.last }
    public var finalActiveSample: GestureRecordedFeature? { samples.last { $0.contactCount > 0 } }

    /// Frames recorded while every selected finger was down. Partial lift
    /// frames describe only the remaining contacts, so classification and
    /// geometric thresholds use these frames instead.
    public var fullContactSamples: [GestureRecordedFeature] {
        samples.filter { $0.contactCount == fingerCount }
    }

    public var finalFullContactSample: GestureRecordedFeature? {
        samples.last { $0.contactCount == fingerCount }
    }
}

public enum GestureRecordingFailure: Equatable, Sendable {
    case unsupportedFingerCount
    case wrongFingerCount(expected: Int, actual: Int)
    case invalidFeature
    case sequenceRegressed
    case durationExceeded
    case frameLimitExceeded
    case releasedWithoutEnoughFrames
    case cancelled
}

public enum GestureRecordingUpdate: Equatable, Sendable {
    case recording(frameCount: Int, progress: Double)
    case accepted(GestureRecordingExample)
    case retry(GestureRecordingFailure)
}

public struct GestureExampleRecorder: Sendable {
    public static let maximumDuration: TimeInterval = 8
    public static let maximumFrameCount = 480
    public static let minimumFrameCount = 2

    public let expectedFingerCount: Int
    private var samples: [GestureRecordedFeature] = []
    private var lastSequence: UInt64?
    private var terminalFailure: GestureRecordingFailure?

    public init(expectedFingerCount: Int) throws {
        guard GestureFrame.supportedContactCounts.contains(expectedFingerCount) else {
            throw GestureRecordingFailure.unsupportedFingerCount
        }
        self.expectedFingerCount = expectedFingerCount
        samples.reserveCapacity(Self.maximumFrameCount)
    }

    public mutating func append(_ features: GestureFeatureVector) -> GestureRecordingUpdate {
        if let terminalFailure { return .retry(terminalFailure) }
        guard features.elapsed.isFinite,
            features.maximumContactMovement.isFinite,
            features.scale.isFinite,
            features.rotationRadians.isFinite,
            features.centroid.isFiniteAndNormalized,
            features.translation.x.isFinite,
            features.translation.y.isFinite
        else {
            return fail(.invalidFeature)
        }
        guard features.placementOrder.count == expectedFingerCount else {
            return fail(
                .wrongFingerCount(
                    expected: expectedFingerCount,
                    actual: features.placementOrder.count
                )
            )
        }
        if let lastSequence, features.sequence <= lastSequence { return fail(.sequenceRegressed) }
        guard features.elapsed <= Self.maximumDuration else { return fail(.durationExceeded) }
        guard samples.count < Self.maximumFrameCount else { return fail(.frameLimitExceeded) }

        lastSequence = features.sequence
        samples.append(GestureRecordedFeature(features))
        if features.contactCount == 0 {
            guard samples.count >= Self.minimumFrameCount else {
                return fail(.releasedWithoutEnoughFrames)
            }
            return .accepted(
                GestureRecordingExample(
                    fingerCount: expectedFingerCount,
                    samples: samples
                )
            )
        }
        return .recording(
            frameCount: samples.count,
            progress: min(features.elapsed / Self.maximumDuration, 1)
        )
    }

    public mutating func cancel() -> GestureRecordingUpdate {
        fail(.cancelled)
    }

    public mutating func destroy() {
        samples.removeAll(keepingCapacity: false)
        lastSequence = nil
        terminalFailure = .cancelled
    }

    private mutating func fail(_ failure: GestureRecordingFailure) -> GestureRecordingUpdate {
        terminalFailure = failure
        samples.removeAll(keepingCapacity: false)
        return .retry(failure)
    }
}

extension GestureRecordingFailure: Error {}
