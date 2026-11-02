import Foundation

public enum GestureShapeTemplateEditError: Error, Equatable, Sendable {
    case cannotRestoreTaughtScale
    case cannotRestoreTaughtOrientation
    case degenerateTemplate
}

public extension GestureShapeTemplate {
    /// Broadens a stored shape template without needing raw teaching traces.
    /// Information discarded by an invariant template cannot be reconstructed,
    /// so narrowing either invariant requires new examples.
    func broadened(
        isScaleInvariant requestedScaleInvariant: Bool,
        isRotationInvariant requestedRotationInvariant: Bool
    ) throws -> GestureShapeTemplate {
        if isScaleInvariant && !requestedScaleInvariant {
            throw GestureShapeTemplateEditError.cannotRestoreTaughtScale
        }
        if isRotationInvariant && !requestedRotationInvariant {
            throw GestureShapeTemplateEditError.cannotRestoreTaughtOrientation
        }

        var vectors = points.map { (x: $0.x, y: $0.y) }
        if !isScaleInvariant && requestedScaleInvariant {
            let scale = vectors.map { hypot($0.x, $0.y) }.max() ?? 0
            guard scale > 0.002 else { throw GestureShapeTemplateEditError.degenerateTemplate }
            vectors = vectors.map { (x: $0.x / scale, y: $0.y / scale) }
        }
        let editedPoints = try vectors.map { try GestureTemplatePoint(x: $0.x, y: $0.y) }
        // Tolerance is relative to the template's extent in every mode, so
        // normalizing taught points to a unit extent keeps it unchanged.
        return try GestureShapeTemplate(
            points: editedPoints,
            isScaleInvariant: requestedScaleInvariant,
            isRotationInvariant: requestedRotationInvariant,
            tolerance: tolerance,
            surfaceAspectRatio: surfaceAspectRatio
        )
    }

    func replacingTolerance(_ value: Double) throws -> GestureShapeTemplate {
        try GestureShapeTemplate(
            points: points,
            isScaleInvariant: isScaleInvariant,
            isRotationInvariant: isRotationInvariant,
            tolerance: min(max(value, 0), GestureShapeTemplate.maximumTolerance),
            surfaceAspectRatio: surfaceAspectRatio
        )
    }

    func replacingRequiredSimilarity(_ value: Double) throws -> GestureShapeTemplate {
        try GestureShapeTemplate(
            points: points,
            isScaleInvariant: isScaleInvariant,
            isRotationInvariant: isRotationInvariant,
            tolerance: GestureShapeTemplate.tolerance(forRequiredSimilarity: value),
            surfaceAspectRatio: surfaceAspectRatio
        )
    }
}
