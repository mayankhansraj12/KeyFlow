import Foundation

/// Derived trial geometry shared by evaluation, threshold derivation, and replay.
/// Every value is computed from bounded, in-memory frame summaries.
enum GestureCalibrationGeometry {
    enum Axis: Equatable, Sendable {
        case horizontal
        case vertical
    }

    struct Travel: Equatable, Sendable {
        let x: Double
        let y: Double

        func along(_ axis: Axis) -> Double {
            switch axis {
            case .horizontal: abs(x)
            case .vertical: abs(y)
            }
        }

        var magnitude: Double { hypot(x, y) }

        var dominanceRatio: Double {
            max(abs(x), abs(y)) / max(min(abs(x), abs(y)), 0.000_001)
        }
    }

    /// Frames at and shortly after a contact-count or contact-set change are
    /// landing or lifting transitions, not resting noise.
    static let noiseSettleInterval: TimeInterval = 0.08

    static func axis(for kind: GestureCalibrationTrialKind) -> Axis? {
        switch kind {
        case .verticalSweep: .vertical
        case .horizontalSweep: .horizontal
        case .neutralContacts, .tap, .physicalClick, .diagonalRejection, .stillnessRejection: nil
        }
    }

    /// Centroid travel of every expected-count frame from the first one, which is
    /// where the production recognizer anchors a complete contact set.
    static func travelPath(
        _ measurement: GestureCalibrationMeasurement
    ) -> [(frame: CalibrationFrameMetric, travel: Travel)] {
        let frames = measurement.expectedContactFrames
        guard let anchor = frames.first else { return [] }
        return frames.map { frame in
            (frame, Travel(x: frame.centroidX - anchor.centroidX, y: frame.centroidY - anchor.centroidY))
        }
    }

    static func netTravel(_ measurement: GestureCalibrationMeasurement) -> Travel? {
        travelPath(measurement).last?.travel
    }

    /// Largest absolute excursion along each axis while the expected contacts were down.
    static func peakTravel(_ measurement: GestureCalibrationMeasurement) -> Travel {
        travelPath(measurement).reduce(Travel(x: 0, y: 0)) { peak, element in
            Travel(x: max(peak.x, abs(element.travel.x)), y: max(peak.y, abs(element.travel.y)))
        }
    }

    /// The axis ratio at the first frame whose travel reaches `distance`, which is
    /// where a recognizer using that activation distance would decide the axis.
    static func dominanceRatio(
        _ measurement: GestureCalibrationMeasurement,
        whenTravelReaches distance: Double,
        along axis: Axis? = nil
    ) -> Double? {
        travelPath(measurement).first { element in
            if let axis { return element.travel.along(axis) >= distance }
            return max(abs(element.travel.x), abs(element.travel.y)) >= distance
        }?.travel.dominanceRatio
    }

    /// Frame-to-frame movement of contacts that persisted between two frames with
    /// the expected count. Transitions and their settle window are excluded so a
    /// staggered landing never inflates the noise estimate.
    static func persistingContactJitter(_ measurement: GestureCalibrationMeasurement) -> [Travel] {
        let expected = measurement.trial.expectedFingerCount
        var samples: [Travel] = []
        samples.reserveCapacity(measurement.frames.count)
        var previous: CalibrationFrameMetric?
        var lastTransition = -TimeInterval.infinity

        for frame in measurement.frames {
            defer { previous = frame }
            guard let prior = previous,
                frame.contactCount == prior.contactCount,
                !slotsChanged(prior, frame)
            else {
                lastTransition = frame.elapsed
                continue
            }
            guard frame.contactCount == expected,
                frame.elapsed - lastTransition >= noiseSettleInterval,
                let delta = persistingDelta(from: prior, to: frame)
            else { continue }
            samples.append(delta)
        }
        return samples
    }

    private static func slotsChanged(_ previous: CalibrationFrameMetric, _ current: CalibrationFrameMetric) -> Bool {
        guard hasAttributedContacts(previous), hasAttributedContacts(current) else { return false }
        return Set(previous.contacts.map(\.slot)) != Set(current.contacts.map(\.slot))
    }

    private static func persistingDelta(
        from previous: CalibrationFrameMetric,
        to current: CalibrationFrameMetric
    ) -> Travel? {
        guard hasAttributedContacts(previous), hasAttributedContacts(current) else {
            // Frames without attributed contacts fall back to the centroid delta,
            // which is only meaningful because the contact count did not change.
            return Travel(x: current.centroidDeltaX, y: current.centroidDeltaY)
        }
        var sumX = 0.0
        var sumY = 0.0
        var count = 0
        for contact in current.contacts {
            guard let earlier = previous.contacts.first(where: { $0.slot == contact.slot }) else { continue }
            sumX += (current.centroidX + contact.x) - (previous.centroidX + earlier.x)
            sumY += (current.centroidY + contact.y) - (previous.centroidY + earlier.y)
            count += 1
        }
        guard count > 0 else { return nil }
        return Travel(x: sumX / Double(count), y: sumY / Double(count))
    }

    static func hasAttributedContacts(_ frame: CalibrationFrameMetric) -> Bool {
        !frame.contacts.isEmpty && frame.contacts.count == frame.contactCount
    }
}

enum RobustStatistics {
    static func median(_ values: [Double]) -> Double? {
        percentile(values, probability: 0.5)
    }

    static func medianAbsoluteDeviation(_ values: [Double]) -> Double? {
        guard let center = median(values) else { return nil }
        return median(values.map { abs($0 - center) })
    }

    static func percentile(_ values: [Double], probability: Double) -> Double? {
        let sorted = values.filter(\.isFinite).sorted()
        guard !sorted.isEmpty else { return nil }
        let bounded = min(max(probability, 0), 1)
        let position = bounded * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        guard lower != upper else { return sorted[lower] }
        let fraction = position - Double(lower)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * fraction
    }
}
