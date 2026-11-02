import Foundation

/// Converts a swipe's activation distance, which the runtime measures as a
/// normalized centroid translation, into physical travel (units of surface
/// height), the unit of contact-movement limits.
enum GestureTravelConversion {
    /// The least physical travel that activates a translation with this
    /// direction and alignment. The runtime accepts any direction within the
    /// alignment cone, so this uses the direction in which a physical unit of
    /// travel covers the most normalized distance. On a square surface it is
    /// `activationDistance` for every direction.
    static func minimumPhysicalTravel(
        activationDistance: Double,
        direction: GestureTranslationDirection,
        minimumAlignment: Double,
        aspectRatio: Double
    ) -> Double {
        let ratio = GestureSurfaceAspect.bounded(aspectRatio)
        guard ratio != GestureSurfaceAspect.square else { return activationDistance }
        let halfAngle =
            direction == .any ? Double.pi : acos(min(max(minimumAlignment, 0), 1))
        var largestScale = 0.0
        for center in centerAngles(of: direction) {
            // The scale is monotonic in sin²θ, so it peaks at an end of the
            // cone or at an axis inside it.
            var angles = [center - halfAngle, center + halfAngle]
            for quarter in -4...4 {
                let axis = Double(quarter) * Double.pi / 2
                if abs(remainder(axis - center, 2 * Double.pi)) <= halfAngle {
                    angles.append(axis)
                }
            }
            for angle in angles {
                largestScale = max(largestScale, normalizedLength(perPhysicalTravelAt: angle, ratio: ratio))
            }
        }
        return largestScale > 0 ? activationDistance / largestScale : activationDistance
    }

    /// Normalized distance covered by one unit of physical travel at `angle`.
    private static func normalizedLength(perPhysicalTravelAt angle: Double, ratio: Double) -> Double {
        hypot(cos(angle) / ratio, sin(angle))
    }

    private static func centerAngles(of direction: GestureTranslationDirection) -> [Double] {
        let quarter = Double.pi / 4
        return switch direction {
        case .right, .any: [0]
        case .upperRight: [quarter]
        case .up: [2 * quarter]
        case .upperLeft: [3 * quarter]
        case .left: [4 * quarter]
        case .lowerLeft: [-3 * quarter]
        case .down: [-2 * quarter]
        case .lowerRight: [-quarter]
        case .horizontal: [0, 4 * quarter]
        case .vertical: [2 * quarter, -2 * quarter]
        }
    }
}
