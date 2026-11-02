import Foundation

/// Measures transform features only from contacts that are still down, each
/// against its own anchored position.
///
/// While every contact stays down the anchor is the initial frame, so the
/// results are exactly the closed-form full-contact features. When the contact
/// set changes (normally a staggered lift), the remaining contacts are
/// re-anchored at their previous-frame positions and the accumulated values are
/// carried forward. Lifting a finger therefore never moves the centroid,
/// translation, spread, scale or rotation; only real motion of contacts that
/// remain down does.
struct GestureContactMotion: Sendable {
    struct Measurement: Equatable, Sendable {
        /// Continuous hand position. It can leave 0...1 slightly after a
        /// release; callers clamp it before reporting.
        let centroid: NormalizedPoint
        let translation: NormalizedVector
        let spread: Double
        let scale: Double
        let rotationRadians: Double
    }

    private static let degenerateSpread = 0.000_001

    private let aspectRatio: Double
    private var anchor: [GestureFrameContact]
    private var anchorCentroid: NormalizedPoint
    private var anchorSpread: Double
    private var anchorBase: Measurement
    private var centroidOffset = NormalizedVector.zero
    private var spreadFactor = 1.0
    private(set) var latest: Measurement

    init(initialContacts: [GestureFrameContact], aspectRatio: Double) {
        self.aspectRatio = GestureSurfaceAspect.bounded(aspectRatio)
        anchor = initialContacts
        let centroid = Self.centroid(initialContacts)
        anchorCentroid = centroid
        let spread = Self.spread(initialContacts, centroid: centroid, aspectRatio: self.aspectRatio)
        anchorSpread = spread
        let base = Measurement(
            centroid: centroid,
            translation: .zero,
            spread: spread,
            scale: 1,
            rotationRadians: 0
        )
        anchorBase = base
        latest = base
    }

    mutating func update(
        contacts: [GestureFrameContact],
        previousContacts: [GestureFrameContact]
    ) -> Measurement {
        guard !contacts.isEmpty else { return latest }
        if !matchesAnchor(contacts) {
            reanchor(contacts: contacts, previousContacts: previousContacts)
        }
        let centroid = Self.centroid(contacts)
        let currentSpread = Self.spread(contacts, centroid: centroid, aspectRatio: aspectRatio)
        let hasSpread = anchorSpread > Self.degenerateSpread
        let measurement = Measurement(
            centroid: NormalizedPoint(
                x: centroid.x + centroidOffset.x,
                y: centroid.y + centroidOffset.y
            ),
            translation: NormalizedVector(
                x: anchorBase.translation.x + (centroid.x - anchorCentroid.x),
                y: anchorBase.translation.y + (centroid.y - anchorCentroid.y)
            ),
            spread: hasSpread ? currentSpread * spreadFactor : anchorBase.spread,
            scale: hasSpread ? anchorBase.scale * (currentSpread / anchorSpread) : anchorBase.scale,
            rotationRadians: anchorBase.rotationRadians
                + meanRotation(of: contacts, around: centroid)
        )
        latest = measurement
        return measurement
    }

    private func matchesAnchor(_ contacts: [GestureFrameContact]) -> Bool {
        contacts.count == anchor.count
            && contacts.allSatisfy { contact in
                anchor.contains { $0.identifier == contact.identifier }
            }
    }

    private mutating func reanchor(
        contacts: [GestureFrameContact],
        previousContacts: [GestureFrameContact]
    ) {
        // Each remaining contact restarts from where it was one frame ago, so
        // only its own motion since then reaches the features. A contact that
        // was not down in the previous frame contributes no motion this frame.
        anchor = contacts.map { contact in
            previousContacts.first { $0.identifier == contact.identifier } ?? contact
        }
        let centroid = Self.centroid(anchor)
        anchorCentroid = centroid
        anchorSpread = Self.spread(anchor, centroid: centroid, aspectRatio: aspectRatio)
        anchorBase = latest
        centroidOffset = NormalizedVector(
            x: latest.centroid.x - centroid.x,
            y: latest.centroid.y - centroid.y
        )
        spreadFactor = anchorSpread > Self.degenerateSpread ? latest.spread / anchorSpread : 1
    }

    private func meanRotation(
        of contacts: [GestureFrameContact],
        around centroid: NormalizedPoint
    ) -> Double {
        var rotationSum = 0.0
        var rotationCount = 0
        for contact in contacts {
            guard let anchored = anchor.first(where: { $0.identifier == contact.identifier })
            else { continue }
            let anchoredAngle = atan2(
                anchored.position.y - anchorCentroid.y,
                (anchored.position.x - anchorCentroid.x) * aspectRatio
            )
            let currentAngle = atan2(
                contact.position.y - centroid.y,
                (contact.position.x - centroid.x) * aspectRatio
            )
            let delta = currentAngle - anchoredAngle
            rotationSum += atan2(sin(delta), cos(delta))
            rotationCount += 1
        }
        guard rotationCount > 0 else { return 0 }
        return rotationSum / Double(rotationCount)
    }

    static func centroid(_ contacts: [GestureFrameContact]) -> NormalizedPoint {
        let sum = contacts.reduce((x: 0.0, y: 0.0)) {
            ($0.x + $1.position.x, $0.y + $1.position.y)
        }
        return NormalizedPoint(
            x: sum.x / Double(contacts.count),
            y: sum.y / Double(contacts.count)
        )
    }

    private static func spread(
        _ contacts: [GestureFrameContact],
        centroid: NormalizedPoint,
        aspectRatio: Double
    ) -> Double {
        contacts.reduce(0) {
            $0 + hypot(($1.position.x - centroid.x) * aspectRatio, $1.position.y - centroid.y)
        } / Double(contacts.count)
    }
}
