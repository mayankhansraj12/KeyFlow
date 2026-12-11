import Foundation

public enum GesturePhysicalClickPhase: String, Equatable, Sendable {
    case none
    case down
    case up
}

public struct GestureFeatureVector: Equatable, Sendable {
    public let sequence: UInt64
    public let elapsed: TimeInterval
    public let contactCount: Int
    public let identityStayedStable: Bool
    public let centroid: NormalizedPoint
    public let translation: NormalizedVector
    public let centroidDelta: NormalizedVector
    public let centroidVelocity: NormalizedVector
    /// Largest distance any contact still down has moved from where it
    /// landed, in physical proportions (units of surface height).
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
    /// Width-to-height ratio the session measured spread, rotation, contact
    /// movement and translation direction with. `translation` and `centroid`
    /// stay in normalized coordinates; `physicalTranslation` is the same
    /// motion in physical proportions.
    public let surfaceAspectRatio: Double
    /// Each contact still down and its physical displacement from where it
    /// landed, so a compound stage can measure movement since it began. Held
    /// only in memory; vectors rebuilt from recordings leave it empty.
    var contactDisplacements: [GestureContactDisplacement] = []

    public init(
        sequence: UInt64,
        elapsed: TimeInterval,
        contactCount: Int,
        identityStayedStable: Bool,
        centroid: NormalizedPoint,
        translation: NormalizedVector,
        centroidDelta: NormalizedVector,
        centroidVelocity: NormalizedVector,
        maximumContactMovement: Double,
        spread: Double,
        scale: Double,
        rotationRadians: Double,
        bounds: NormalizedBounds,
        principalAxis: GesturePrincipalAxis,
        initialZone: GestureSurfaceZone,
        currentZone: GestureSurfaceZone,
        placementOrder: [Int],
        releaseOrder: [Int],
        stationaryDuration: TimeInterval,
        physicalClickPhase: GesturePhysicalClickPhase = .none,
        surfaceAspectRatio: Double = GestureSurfaceAspect.square
    ) {
        self.sequence = sequence
        self.elapsed = elapsed
        self.contactCount = contactCount
        self.identityStayedStable = identityStayedStable
        self.centroid = centroid
        self.translation = translation
        self.centroidDelta = centroidDelta
        self.centroidVelocity = centroidVelocity
        self.maximumContactMovement = maximumContactMovement
        self.spread = spread
        self.scale = scale
        self.rotationRadians = rotationRadians
        self.bounds = bounds
        self.principalAxis = principalAxis
        self.initialZone = initialZone
        self.currentZone = currentZone
        self.placementOrder = placementOrder
        self.releaseOrder = releaseOrder
        self.stationaryDuration = stationaryDuration
        self.physicalClickPhase = physicalClickPhase
        self.surfaceAspectRatio = GestureSurfaceAspect.bounded(surfaceAspectRatio)
    }

    /// `translation` with x scaled by `surfaceAspectRatio`, so its direction
    /// is the hand's physical direction on the surface.
    public var physicalTranslation: NormalizedVector {
        GestureSurfaceAspect.physical(translation, ratio: surfaceAspectRatio)
    }

    public func withPhysicalClickPhase(
        _ phase: GesturePhysicalClickPhase,
        sequence: UInt64,
        elapsed: TimeInterval
    ) -> GestureFeatureVector {
        var vector = GestureFeatureVector(
            sequence: sequence,
            elapsed: elapsed,
            contactCount: contactCount,
            identityStayedStable: identityStayedStable,
            centroid: centroid,
            translation: translation,
            centroidDelta: .zero,
            centroidVelocity: .zero,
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
            physicalClickPhase: phase,
            surfaceAspectRatio: surfaceAspectRatio
        )
        vector.contactDisplacements = contactDisplacements
        return vector
    }
}

/// How far one contact has moved from where it landed, with x scaled by the
/// surface aspect ratio. Identifies the contact only within its session.
struct GestureContactDisplacement: Equatable, Sendable {
    let identifier: Int32
    let offset: NormalizedVector
}

public enum GestureFeatureExtractionError: Error, Equatable, Sendable {
    case unsupportedInitialContactCount(Int)
    case contactCountIncreased
    case identityChanged
    case timestampRegressed
    case sessionAlreadyReleased
}
