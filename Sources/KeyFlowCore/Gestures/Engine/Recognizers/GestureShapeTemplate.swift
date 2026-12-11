import Foundation

public enum GestureShapeTemplateError: Error, Equatable, Sendable {
    case insufficientPoints
    case tooManyPoints
    case invalidPoint
    case invalidTolerance
    case insufficientExamples(required: Int)
    case unusableExample(index: Int)
    case invalidSurfaceAspectRatio
}

public struct GestureTemplatePoint: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) throws {
        guard x.isFinite, y.isFinite, abs(x) <= 4, abs(y) <= 4 else {
            throw GestureShapeTemplateError.invalidPoint
        }
        self.x = x
        self.y = y
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            x: container.decode(Double.self, forKey: .x),
            y: container.decode(Double.self, forKey: .y)
        )
    }
}

public struct GestureShapeTemplate: Codable, Equatable, Sendable {
    public static let maximumPointCount = 32
    public static let minimumPointCount = 4
    public static let minimumRequiredSimilarity = 0.01
    public static let maximumRequiredSimilarity = 1.0
    public static let maximumDistance = sqrt(2.0)
    public static let maximumTolerance = maximumDistance * (1 - minimumRequiredSimilarity)

    public let points: [GestureTemplatePoint]
    public let isScaleInvariant: Bool
    public let isRotationInvariant: Bool
    /// Mean point distance a trace may have, relative to the template's own
    /// extent (see `GestureShapeMatcher.referenceExtent(of:)`).
    public let tolerance: Double
    /// Surface width-to-height ratio the points were measured with. Traces are
    /// mapped with the same ratio before comparison, so every match happens in
    /// physical proportions. Persisted only when it differs from 1.
    public let surfaceAspectRatio: Double

    public init(
        points: [GestureTemplatePoint],
        isScaleInvariant: Bool,
        isRotationInvariant: Bool,
        tolerance: Double,
        surfaceAspectRatio: Double = GestureSurfaceAspect.square
    ) throws {
        guard points.count >= Self.minimumPointCount else {
            throw GestureShapeTemplateError.insufficientPoints
        }
        guard points.count <= Self.maximumPointCount else {
            throw GestureShapeTemplateError.tooManyPoints
        }
        guard tolerance.isFinite, (0...Self.maximumTolerance).contains(tolerance) else {
            throw GestureShapeTemplateError.invalidTolerance
        }
        guard surfaceAspectRatio.isFinite,
            GestureSurfaceAspect.supportedRange.contains(surfaceAspectRatio)
        else { throw GestureShapeTemplateError.invalidSurfaceAspectRatio }
        self.points = points
        self.isScaleInvariant = isScaleInvariant
        self.isRotationInvariant = isRotationInvariant
        self.tolerance = tolerance
        self.surfaceAspectRatio = surfaceAspectRatio
    }

    public var requiredSimilarity: Double {
        1 - min(max(tolerance / Self.maximumDistance, 0), 1)
    }

    public static func tolerance(forRequiredSimilarity value: Double) -> Double {
        let similarity = min(max(value, minimumRequiredSimilarity), maximumRequiredSimilarity)
        return maximumDistance * (1 - similarity)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            points: container.decode([GestureTemplatePoint].self, forKey: .points),
            isScaleInvariant: container.decode(Bool.self, forKey: .isScaleInvariant),
            isRotationInvariant: container.decode(Bool.self, forKey: .isRotationInvariant),
            tolerance: container.decode(Double.self, forKey: .tolerance),
            surfaceAspectRatio: container.decodeIfPresent(
                Double.self,
                forKey: .surfaceAspectRatio
            ) ?? GestureSurfaceAspect.square
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(points, forKey: .points)
        try container.encode(isScaleInvariant, forKey: .isScaleInvariant)
        try container.encode(isRotationInvariant, forKey: .isRotationInvariant)
        try container.encode(tolerance, forKey: .tolerance)
        if surfaceAspectRatio != GestureSurfaceAspect.square {
            try container.encode(surfaceAspectRatio, forKey: .surfaceAspectRatio)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case points
        case isScaleInvariant
        case isRotationInvariant
        case tolerance
        case surfaceAspectRatio
    }
}

public enum GestureShapeTemplateBuilder {
    public static let requiredExampleCount = 3

    /// - Parameter surfaceAspectRatio: physical width divided by height of the
    ///   surface the examples were recorded on; stored in the template.
    public static func derive(
        examples: [[NormalizedPoint]],
        isScaleInvariant: Bool,
        isRotationInvariant: Bool,
        requiredSimilarity: Double? = nil,
        surfaceAspectRatio: Double = GestureSurfaceAspect.square
    ) throws -> GestureShapeTemplate {
        guard examples.count >= requiredExampleCount else {
            throw GestureShapeTemplateError.insufficientExamples(required: requiredExampleCount)
        }
        let aspectRatio = GestureSurfaceAspect.bounded(surfaceAspectRatio)
        var canonical = try examples.enumerated().map { index, points in
            guard
                let path = GestureShapeMatcher.canonicalPath(
                    points,
                    pointCount: GestureShapeTemplate.maximumPointCount,
                    isScaleInvariant: isScaleInvariant,
                    surfaceAspectRatio: aspectRatio
                )
            else { throw GestureShapeTemplateError.unusableExample(index: index) }
            return path
        }
        if isRotationInvariant, let reference = canonical.first {
            canonical = canonical.map {
                GestureShapeMatcher.alignRotation($0, to: reference)
            }
        }
        let averaged = try (0..<GestureShapeTemplate.maximumPointCount).map { pointIndex in
            let x = canonical.reduce(0) { $0 + $1[pointIndex].x } / Double(canonical.count)
            let y = canonical.reduce(0) { $0 + $1[pointIndex].y } / Double(canonical.count)
            return try GestureTemplatePoint(x: x, y: y)
        }
        let extent = GestureShapeMatcher.referenceExtent(
            of: averaged,
            isScaleInvariant: isScaleInvariant
        )
        let distances = canonical.map { GestureShapeMatcher.distance($0, averaged) / extent }
        let learnedTolerance = min(
            max(percentile(distances, 0.95) * 1.25 + 0.015, 0.03),
            0.35
        )
        let tolerance =
            requiredSimilarity.map {
                GestureShapeTemplate.tolerance(forRequiredSimilarity: $0)
            }
            ?? learnedTolerance
        return try GestureShapeTemplate(
            points: averaged,
            isScaleInvariant: isScaleInvariant,
            isRotationInvariant: isRotationInvariant,
            tolerance: tolerance,
            surfaceAspectRatio: aspectRatio
        )
    }

    private static func percentile(_ values: [Double], _ percentile: Double) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let position = min(max(percentile, 0), 1) * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        guard lower != upper else { return sorted[lower] }
        return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
    }
}

public enum GestureShapeMatcher {
    /// Smallest farthest-point distance a path can have and still define a
    /// shape; anything shorter is treated as stationary.
    static let minimumExtent = 0.002

    /// A bounded, release-time assessment of a complete shape trace.
    ///
    /// `similarity` is deliberately separate from recognizer progress. Shape
    /// gestures cannot be judged reliably until the user lifts because an
    /// incomplete trace can still become many different shapes.
    public struct Assessment: Equatable, Sendable {
        public let distance: Double
        public let similarity: Double
        public let requiredSimilarity: Double
        public let didMatch: Bool
    }

    public static func matches(
        path: [NormalizedPoint],
        template: GestureShapeTemplate
    ) -> Bool {
        assess(path: path, template: template)?.didMatch == true
    }

    public static func assess(
        path: [NormalizedPoint],
        template: GestureShapeTemplate
    ) -> Assessment? {
        guard
            var canonical = canonicalPath(
                path,
                pointCount: template.points.count,
                isScaleInvariant: template.isScaleInvariant,
                surfaceAspectRatio: template.surfaceAspectRatio
            )
        else { return nil }
        if template.isRotationInvariant {
            canonical = alignRotation(canonical, to: template.points)
        }
        let measuredDistance = distance(canonical, template.points)
        guard measuredDistance.isFinite else { return nil }
        // Distances are taken relative to the template's own extent, so the
        // canonical points live in a two-unit square around the trace origin
        // for every invariance mode. Dividing by its half-diagonal follows the
        // conventional unistroke similarity mapping and keeps the value in 0...1.
        let relativeDistance = measuredDistance / referenceExtent(of: template)
        let similarity = 1 - min(max(relativeDistance / GestureShapeTemplate.maximumDistance, 0), 1)
        let requiredSimilarity = template.requiredSimilarity
        return Assessment(
            distance: measuredDistance,
            similarity: similarity,
            requiredSimilarity: requiredSimilarity,
            didMatch: similarity >= requiredSimilarity
        )
    }

    /// Returns true only when two templates using the same canonicalization
    /// could accept at least one common trace. Mixed invariance modes remain a
    /// conservative overlap because they do not share a single coordinate
    /// space that can be compared statically.
    public static func templatesCanOverlap(
        _ lhs: GestureShapeTemplate,
        _ rhs: GestureShapeTemplate
    ) -> Bool {
        guard lhs.isScaleInvariant == rhs.isScaleInvariant,
            lhs.isRotationInvariant == rhs.isRotationInvariant,
            lhs.points.count == rhs.points.count,
            lhs.surfaceAspectRatio == rhs.surfaceAspectRatio
        else { return true }
        let comparableRight =
            lhs.isRotationInvariant
            ? alignRotation(rhs.points, to: lhs.points)
            : rhs.points
        return distance(lhs.points, comparableRight)
            <= lhs.tolerance * referenceExtent(of: lhs) + rhs.tolerance * referenceExtent(of: rhs)
    }

    /// The length that turns a canonical distance into a relative one.
    /// Scale-invariant traces are normalized to a unit farthest point, so their
    /// extent is 1. Taught-size templates keep raw offsets and are measured
    /// against their own farthest point instead; otherwise any short trace
    /// would sit within tolerance of a small taught shape.
    public static func referenceExtent(of template: GestureShapeTemplate) -> Double {
        referenceExtent(of: template.points, isScaleInvariant: template.isScaleInvariant)
    }

    static func referenceExtent(
        of points: [GestureTemplatePoint],
        isScaleInvariant: Bool
    ) -> Double {
        guard !isScaleInvariant else { return 1 }
        let farthest = points.reduce(0) { max($0, hypot($1.x, $1.y)) }
        return max(farthest, minimumExtent)
    }

    /// Aligns one resampled path to another using the least-squares optimal
    /// 2D rotation. This covers the full circle without discrete angle steps
    /// or an unstable farthest-point anchor.
    public static func alignRotation(
        _ source: [GestureTemplatePoint],
        to target: [GestureTemplatePoint]
    ) -> [GestureTemplatePoint] {
        guard source.count == target.count, !source.isEmpty else { return source }
        var dot = 0.0
        var cross = 0.0
        for (sourcePoint, targetPoint) in zip(source, target) {
            dot += sourcePoint.x * targetPoint.x + sourcePoint.y * targetPoint.y
            cross += sourcePoint.x * targetPoint.y - sourcePoint.y * targetPoint.x
        }
        guard dot.isFinite, cross.isFinite, abs(dot) + abs(cross) > 0.000_000_1 else {
            return source
        }
        let angle = atan2(cross, dot)
        let cosine = cos(angle)
        let sine = sin(angle)
        let rotated = source.compactMap { point in
            try? GestureTemplatePoint(
                x: point.x * cosine - point.y * sine,
                y: point.x * sine + point.y * cosine
            )
        }
        return rotated.count == source.count ? rotated : source
    }

    /// - Parameter surfaceAspectRatio: physical width divided by height; x is
    ///   scaled by it before resampling so paths keep physical proportions.
    public static func canonicalPath(
        _ points: [NormalizedPoint],
        pointCount: Int,
        isScaleInvariant: Bool,
        surfaceAspectRatio: Double = GestureSurfaceAspect.square
    ) -> [GestureTemplatePoint]? {
        guard pointCount >= GestureShapeTemplate.minimumPointCount,
            pointCount <= GestureShapeTemplate.maximumPointCount,
            points.allSatisfy(\.isFiniteAndNormalized)
        else { return nil }
        let aspectRatio = GestureSurfaceAspect.bounded(surfaceAspectRatio)
        let physical = points.map { NormalizedPoint(x: $0.x * aspectRatio, y: $0.y) }
        let filtered = removeNoise(physical)
        guard let resampled = resample(filtered, count: pointCount) else { return nil }
        let origin = resampled[0]
        var vectors = resampled.map { (x: $0.x - origin.x, y: $0.y - origin.y) }
        if isScaleInvariant {
            let scale = vectors.map { hypot($0.x, $0.y) }.max() ?? 0
            guard scale > minimumExtent else { return nil }
            vectors = vectors.map { (x: $0.x / scale, y: $0.y / scale) }
        }
        return try? vectors.map { try GestureTemplatePoint(x: $0.x, y: $0.y) }
    }

    public static func distance(
        _ lhs: [GestureTemplatePoint],
        _ rhs: [GestureTemplatePoint]
    ) -> Double {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return .infinity }
        return zip(lhs, rhs).reduce(0) {
            $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y)
        } / Double(lhs.count)
    }

    private static func removeNoise(_ points: [NormalizedPoint]) -> [NormalizedPoint] {
        guard let first = points.first else { return [] }
        var filtered = [first]
        filtered.reserveCapacity(min(points.count, 128))
        for point in points.dropFirst() {
            guard let last = filtered.last,
                hypot(point.x - last.x, point.y - last.y) >= 0.001
            else { continue }
            filtered.append(point)
        }
        return filtered
    }

    private static func resample(
        _ points: [NormalizedPoint],
        count: Int
    ) -> [NormalizedPoint]? {
        guard points.count >= 2 else { return nil }
        var lengths: [Double] = [0]
        lengths.reserveCapacity(points.count)
        for index in 1..<points.count {
            let segment = hypot(
                points[index].x - points[index - 1].x,
                points[index].y - points[index - 1].y
            )
            lengths.append(lengths[index - 1] + segment)
        }
        guard let total = lengths.last, total >= 0.005 else { return nil }
        var output: [NormalizedPoint] = []
        output.reserveCapacity(count)
        var segmentIndex = 1
        for sampleIndex in 0..<count {
            let target = total * Double(sampleIndex) / Double(count - 1)
            while segmentIndex < lengths.count - 1, lengths[segmentIndex] < target {
                segmentIndex += 1
            }
            let lowerLength = lengths[segmentIndex - 1]
            let upperLength = lengths[segmentIndex]
            let fraction =
                upperLength > lowerLength
                ? (target - lowerLength) / (upperLength - lowerLength) : 0
            let lower = points[segmentIndex - 1]
            let upper = points[segmentIndex]
            output.append(
                NormalizedPoint(
                    x: lower.x + (upper.x - lower.x) * fraction,
                    y: lower.y + (upper.y - lower.y) * fraction
                )
            )
        }
        return output
    }
}
