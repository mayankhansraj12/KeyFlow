import Foundation

public struct GestureFeatureExtractor: Sendable {
    private let initialFrame: GestureFrame
    private let initialPositions: [Int32: NormalizedPoint]
    private let contactOrdinals: [Int32: Int]
    private let initialCentroid: NormalizedPoint
    private let placementOrder: [Int]
    private let surfaceAspectRatio: Double
    private var motion: GestureContactMotion
    private var previousFrame: GestureFrame
    private var previousCentroid: NormalizedPoint
    private var releasedIdentifiers: Set<Int32> = []
    private var releaseOrder: [Int] = []
    private var stationaryDuration: TimeInterval = 0
    private var maximumObservedContactMovement = 0.0
    private var hasReleased = false

    /// - Parameter surfaceAspectRatio: physical width divided by height of the
    ///   touch surface. Spread, scale, rotation, contact movement and the
    ///   principal axis are measured after scaling x by this ratio; the
    ///   default keeps the square-surface geometry.
    public init(
        initialFrame: GestureFrame,
        surfaceAspectRatio: Double = GestureSurfaceAspect.square
    ) throws(GestureFeatureExtractionError) {
        guard GestureFrame.supportedContactCounts.contains(initialFrame.contacts.count) else {
            throw GestureFeatureExtractionError.unsupportedInitialContactCount(initialFrame.contacts.count)
        }
        self.initialFrame = initialFrame
        var positions: [Int32: NormalizedPoint] = [:]
        var ordinals: [Int32: Int] = [:]
        for (index, contact) in initialFrame.contacts.enumerated() {
            positions[contact.identifier] = contact.position
            ordinals[contact.identifier] = index + 1
        }
        initialPositions = positions
        contactOrdinals = ordinals
        let aspectRatio = GestureSurfaceAspect.bounded(surfaceAspectRatio)
        self.surfaceAspectRatio = aspectRatio
        motion = GestureContactMotion(
            initialContacts: initialFrame.contacts,
            aspectRatio: aspectRatio
        )
        let centroid = motion.latest.centroid
        initialCentroid = centroid
        placementOrder = initialFrame.contacts.indices.map { $0 + 1 }
        previousFrame = initialFrame
        previousCentroid = centroid
    }

    public mutating func update(
        with frame: GestureFrame
    ) throws(GestureFeatureExtractionError) -> GestureFeatureVector {
        guard !hasReleased else { throw GestureFeatureExtractionError.sessionAlreadyReleased }
        guard frame.timestamp >= previousFrame.timestamp else {
            throw GestureFeatureExtractionError.timestampRegressed
        }
        guard frame.contacts.count <= initialFrame.contacts.count else {
            throw GestureFeatureExtractionError.contactCountIncreased
        }
        for contact in frame.contacts {
            guard initialPositions[contact.identifier] != nil else {
                throw GestureFeatureExtractionError.identityChanged
            }
        }
        recordReleases(activeContacts: frame.contacts)

        // Every motion feature comes from contacts that are still down, so a
        // staggered lift cannot look like a swipe, pinch or rotation.
        let measurement = motion.update(
            contacts: frame.contacts,
            previousContacts: previousFrame.contacts
        )
        let centroid = measurement.centroid
        let delta = NormalizedVector(
            x: centroid.x - previousCentroid.x,
            y: centroid.y - previousCentroid.y
        )
        let translation = measurement.translation
        let frameDuration = frame.timestamp - previousFrame.timestamp
        let velocity = Self.velocity(delta: delta, duration: frameDuration)
        if delta.magnitude <= 0.0015 {
            stationaryDuration += frameDuration
        } else {
            stationaryDuration = 0
        }
        let reportedCentroid = centroid.clamped
        let bounds = Self.bounds(frame.contacts, fallback: reportedCentroid)
        let displacements = contactDisplacements(frame.contacts)
        for displacement in displacements {
            maximumObservedContactMovement = max(
                maximumObservedContactMovement,
                displacement.offset.magnitude
            )
        }
        var vector = GestureFeatureVector(
            sequence: frame.sequence,
            elapsed: frame.timestamp - initialFrame.timestamp,
            contactCount: frame.contacts.count,
            identityStayedStable: true,
            centroid: reportedCentroid,
            translation: translation,
            centroidDelta: delta,
            centroidVelocity: velocity,
            maximumContactMovement: maximumObservedContactMovement,
            spread: measurement.spread,
            scale: measurement.scale,
            rotationRadians: measurement.rotationRadians,
            bounds: bounds,
            principalAxis: GesturePrincipalAxis(
                translation: GestureSurfaceAspect.physical(translation, ratio: surfaceAspectRatio)
            ),
            initialZone: GestureSurfaceZone.containing(initialCentroid),
            currentZone: GestureSurfaceZone.containing(reportedCentroid),
            placementOrder: placementOrder,
            releaseOrder: releaseOrder,
            stationaryDuration: stationaryDuration,
            surfaceAspectRatio: surfaceAspectRatio
        )
        vector.contactDisplacements = displacements
        previousFrame = frame
        previousCentroid = centroid
        if frame.contacts.isEmpty { hasReleased = true }
        return vector
    }

    private mutating func recordReleases(activeContacts: [GestureFrameContact]) {
        for contact in initialFrame.contacts
        where !activeContacts.contains(where: { $0.identifier == contact.identifier }) {
            guard releasedIdentifiers.insert(contact.identifier).inserted,
                let ordinal = contactOrdinals[contact.identifier]
            else { continue }
            releaseOrder.append(ordinal)
        }
    }

    /// Measured in physical proportions, like spread and rotation, so the
    /// same finger motion counts the same in every direction.
    private func contactDisplacements(
        _ contacts: [GestureFrameContact]
    ) -> [GestureContactDisplacement] {
        contacts.compactMap { contact in
            guard let initial = initialPositions[contact.identifier] else { return nil }
            return GestureContactDisplacement(
                identifier: contact.identifier,
                offset: GestureSurfaceAspect.physical(
                    NormalizedVector(
                        x: contact.position.x - initial.x,
                        y: contact.position.y - initial.y
                    ),
                    ratio: surfaceAspectRatio
                )
            )
        }
    }

    private static func velocity(
        delta: NormalizedVector,
        duration: TimeInterval
    ) -> NormalizedVector {
        guard duration > 0 else { return .zero }
        let maximumMagnitude = 10.0
        let raw = NormalizedVector(x: delta.x / duration, y: delta.y / duration)
        guard raw.magnitude > maximumMagnitude else { return raw }
        let scale = maximumMagnitude / raw.magnitude
        return NormalizedVector(x: raw.x * scale, y: raw.y * scale)
    }

    private static func bounds(
        _ contacts: [GestureFrameContact],
        fallback: NormalizedPoint
    ) -> NormalizedBounds {
        guard let first = contacts.first else {
            return NormalizedBounds(minimum: fallback, maximum: fallback)
        }
        var minimum = first.position
        var maximum = first.position
        for contact in contacts.dropFirst() {
            minimum = NormalizedPoint(
                x: min(minimum.x, contact.position.x),
                y: min(minimum.y, contact.position.y)
            )
            maximum = NormalizedPoint(
                x: max(maximum.x, contact.position.x),
                y: max(maximum.y, contact.position.y)
            )
        }
        return NormalizedBounds(minimum: minimum, maximum: maximum)
    }
}
