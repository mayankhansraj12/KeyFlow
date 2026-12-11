import Foundation

public struct NormalizedPoint: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public var isFiniteAndNormalized: Bool {
        x.isFinite && y.isFinite && (0...1).contains(x) && (0...1).contains(y)
    }

    public var clamped: NormalizedPoint {
        NormalizedPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    }
}

public struct NormalizedVector: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = NormalizedVector(x: 0, y: 0)
    public var magnitude: Double { hypot(x, y) }
}

public struct NormalizedBounds: Codable, Equatable, Sendable {
    public let minimum: NormalizedPoint
    public let maximum: NormalizedPoint

    public init(minimum: NormalizedPoint, maximum: NormalizedPoint) {
        self.minimum = minimum
        self.maximum = maximum
    }

    public var width: Double { maximum.x - minimum.x }
    public var height: Double { maximum.y - minimum.y }
    public var aspectRatio: Double { width / max(height, 0.000_001) }
}

public enum GestureSurfaceZone: String, Codable, CaseIterable, Sendable {
    case upperLeft
    case upperCenter
    case upperRight
    case centerLeft
    case center
    case centerRight
    case lowerLeft
    case lowerCenter
    case lowerRight

    public static func containing(_ point: NormalizedPoint) -> GestureSurfaceZone {
        let column = min(Int(point.clamped.x * 3), 2)
        let row = min(Int(point.clamped.y * 3), 2)
        return switch (row, column) {
        case (2, 0): .upperLeft
        case (2, 1): .upperCenter
        case (2, 2): .upperRight
        case (1, 0): .centerLeft
        case (1, 1): .center
        case (1, 2): .centerRight
        case (0, 0): .lowerLeft
        case (0, 1): .lowerCenter
        default: .lowerRight
        }
    }
}

public enum GesturePrincipalAxis: String, Codable, Sendable {
    case stationary
    case horizontal
    case vertical
    case diagonal

    /// The single classification shared by live features and compound-stage
    /// rebasing, so both report the same axis for the same translation.
    public init(translation: NormalizedVector) {
        if translation.magnitude <= 0.002 {
            self = .stationary
        } else if abs(translation.x) > abs(translation.y) * 1.2 {
            self = .horizontal
        } else if abs(translation.y) > abs(translation.x) * 1.2 {
            self = .vertical
        } else {
            self = .diagonal
        }
    }
}

/// Physical width-to-height proportion of the touch surface. Normalized
/// coordinates stretch each axis independently, so angles, spread and shape
/// paths are measured only after x is multiplied by this ratio. A ratio of 1
/// keeps the historical square-surface geometry.
public enum GestureSurfaceAspect {
    public static let square = 1.0
    public static let supportedRange = 0.25...4.0

    /// Returns `ratio` when it is a plausible surface proportion; any other
    /// value falls back to the square geometry instead of distorting features.
    public static func bounded(_ ratio: Double) -> Double {
        guard ratio.isFinite, supportedRange.contains(ratio) else { return square }
        return ratio
    }

    /// `vector` in physical proportions: x is scaled by `ratio`, so lengths
    /// and angles are in units of the surface height. A ratio of 1 returns
    /// `vector` unchanged.
    public static func physical(_ vector: NormalizedVector, ratio: Double) -> NormalizedVector {
        NormalizedVector(x: vector.x * bounded(ratio), y: vector.y)
    }
}
