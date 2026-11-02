import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Shape scoring and surface aspect regressions")
struct ShapeScoringRegressionTests {
    @Test("A small taught Z rejects a drifting tap and a straight swipe but accepts true Zs")
    func taughtSizeZRejectsNearlyAnything() throws {
        for isRotationInvariant in [false, true] {
            let template = try GestureShapeTemplateBuilder.derive(
                examples: [
                    zPath(), zPath(offset: (0.01, 0.003), scale: 0.97), zPath(offset: (-0.02, 0.01), scale: 1.03),
                ],
                isScaleInvariant: false,
                isRotationInvariant: isRotationInvariant,
                requiredSimilarity: 0.85
            )
            let wobblyZ = zPath(offset: (0.2, -0.15), scale: 1.04).enumerated().map { index, point in
                NormalizedPoint(x: point.x, y: point.y + (index.isMultiple(of: 2) ? 0.003 : -0.003))
            }
            let drift = (0..<8).map {
                NormalizedPoint(x: 0.5 + 0.0012 * Double($0), y: 0.5 + 0.0008 * Double($0 % 3))
            }
            let swipe = (0..<12).map { NormalizedPoint(x: 0.4 + 0.012 * Double($0), y: 0.5) }

            #expect(GestureShapeMatcher.matches(path: wobblyZ, template: template))
            #expect(!GestureShapeMatcher.matches(path: drift, template: template))
            #expect(!GestureShapeMatcher.matches(path: swipe, template: template))
        }
    }

    @Test("Taught-size and scale-invariant templates score a trace on the same scale")
    func taughtAndInvariantSimilarityAgree() throws {
        let examples = [zPath(), zPath(offset: (0.01, 0)), zPath(offset: (0, 0.01))]
        let taught = try GestureShapeTemplateBuilder.derive(
            examples: examples,
            isScaleInvariant: false,
            isRotationInvariant: false,
            requiredSimilarity: 0.85
        )
        let invariant = try GestureShapeTemplateBuilder.derive(
            examples: examples,
            isScaleInvariant: true,
            isRotationInvariant: false,
            requiredSimilarity: 0.85
        )
        let swipe = (0..<12).map { NormalizedPoint(x: 0.4 + 0.0128 * Double($0), y: 0.5) }
        let bowed = zPath().enumerated().map { index, point in
            NormalizedPoint(x: point.x + ((8..<17).contains(index) ? 0.015 : 0), y: point.y)
        }

        for path in [swipe, bowed] {
            let taughtScore = try #require(GestureShapeMatcher.assess(path: path, template: taught))
            let invariantScore = try #require(GestureShapeMatcher.assess(path: path, template: invariant))
            #expect(abs(taughtScore.similarity - invariantScore.similarity) < 0.03)
        }
        #expect(abs(GestureShapeMatcher.referenceExtent(of: invariant) - 1) < 0.000_001)
        #expect(abs(GestureShapeMatcher.referenceExtent(of: taught) - hypot(0.1, 0.1)) < 0.005)
    }

    @Test("Broadening a taught shape keeps its relative tolerance and surface ratio")
    func broadeningKeepsRelativeTolerance() throws {
        let taught = try GestureShapeTemplateBuilder.derive(
            examples: [zPath(), zPath(offset: (0.01, 0)), zPath(offset: (0, 0.01))],
            isScaleInvariant: false,
            isRotationInvariant: false,
            requiredSimilarity: 0.85,
            surfaceAspectRatio: 1.6
        )
        let flexible = try taught.broadened(isScaleInvariant: true, isRotationInvariant: true)
        let swipe = (0..<12).map { NormalizedPoint(x: 0.4 + 0.012 * Double($0), y: 0.5) }

        #expect(abs(flexible.requiredSimilarity - 0.85) < 0.000_001)
        #expect(flexible.surfaceAspectRatio == 1.6)
        #expect(try taught.replacingRequiredSimilarity(0.9).surfaceAspectRatio == 1.6)
        #expect(!GestureShapeMatcher.matches(path: swipe, template: flexible))
    }

    @Test("Any-angle shapes keep physical proportions on a wide surface")
    func anyAngleShapeUsesPhysicalProportions() throws {
        let aspect = 1.6
        let upright = physicalZ(rotation: 0)
        let examples = [upright, upright, upright].map { normalized($0, aspect: aspect) }
        let quarterTurn = normalized(physicalZ(rotation: .pi / 2), aspect: aspect)
        let aware = try GestureShapeTemplateBuilder.derive(
            examples: examples,
            isScaleInvariant: true,
            isRotationInvariant: true,
            requiredSimilarity: 0.92,
            surfaceAspectRatio: aspect
        )
        let squareAssumption = try GestureShapeTemplateBuilder.derive(
            examples: examples,
            isScaleInvariant: true,
            isRotationInvariant: true,
            requiredSimilarity: 0.92
        )

        let awareScore = try #require(GestureShapeMatcher.assess(path: quarterTurn, template: aware))
        let squareScore = try #require(
            GestureShapeMatcher.assess(path: quarterTurn, template: squareAssumption)
        )

        #expect(awareScore.didMatch)
        #expect(awareScore.similarity > 0.99)
        #expect(!squareScore.didMatch)
    }

    @Test("The surface ratio persists only when it is not square")
    func surfaceRatioPersistence() throws {
        let examples = [zPath(), zPath(offset: (0.01, 0)), zPath(offset: (0, 0.01))]
        let square = try GestureShapeTemplateBuilder.derive(
            examples: examples,
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        let wide = try GestureShapeTemplateBuilder.derive(
            examples: examples,
            isScaleInvariant: true,
            isRotationInvariant: false,
            surfaceAspectRatio: 1.6
        )
        let squareJSON = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(square)) as? [String: Any]
        )

        #expect(squareJSON["surfaceAspectRatio"] == nil)
        #expect(try roundTrip(square) == square)
        #expect(try roundTrip(wide) == wide)
        #expect(wide.surfaceAspectRatio == 1.6)
        #expect(throws: GestureShapeTemplateError.invalidSurfaceAspectRatio) {
            try GestureShapeTemplate(
                points: wide.points,
                isScaleInvariant: true,
                isRotationInvariant: false,
                tolerance: wide.tolerance,
                surfaceAspectRatio: 9
            )
        }
    }

    @Test("Rotation does not depend on hand orientation once the surface ratio is known")
    func rotationIsOrientationIndependent() throws {
        let aspect = 1.6
        let turn = 0.3
        let horizontal = try rotation(of: [(-0.2, 0), (0.2, 0)], by: turn, aspect: aspect)
        let vertical = try rotation(of: [(0, -0.2), (0, 0.2)], by: turn, aspect: aspect)
        let horizontalSquare = try rotation(of: [(-0.2, 0), (0.2, 0)], by: turn, aspect: aspect, measuredWith: 1)
        let verticalSquare = try rotation(of: [(0, -0.2), (0, 0.2)], by: turn, aspect: aspect, measuredWith: 1)

        #expect(abs(horizontal - turn) < 0.000_1)
        #expect(abs(vertical - turn) < 0.000_1)
        #expect(abs(horizontalSquare - verticalSquare) > 0.1)
    }

    /// Rotates a physical hand (units of surface height, centred on the
    /// surface) and measures it in normalized coordinates.
    private func rotation(
        of hand: [(Double, Double)],
        by radians: Double,
        aspect: Double,
        measuredWith measuredAspect: Double? = nil
    ) throws -> Double {
        func frame(_ sequence: UInt64, _ angle: Double) throws -> GestureFrame {
            try GestureFrame(
                sequence: sequence,
                timestamp: Double(sequence) * 0.05,
                contacts: hand.enumerated().map { index, point in
                    let x = point.0 * cos(angle) - point.1 * sin(angle)
                    let y = point.0 * sin(angle) + point.1 * cos(angle)
                    return GestureFrameContact(
                        identifier: Int32(index + 1),
                        position: NormalizedPoint(x: 0.5 + x / aspect, y: 0.5 + y)
                    )
                }
            )
        }
        var extractor = try GestureFeatureExtractor(
            initialFrame: frame(1, 0),
            surfaceAspectRatio: measuredAspect ?? aspect
        )
        _ = try extractor.update(with: frame(2, radians / 2))
        return try extractor.update(with: frame(3, radians)).rotationRadians
    }

    private func roundTrip(_ template: GestureShapeTemplate) throws -> GestureShapeTemplate {
        try JSONDecoder().decode(GestureShapeTemplate.self, from: JSONEncoder().encode(template))
    }

    /// A Z about 0.1 wide and tall: top bar, diagonal, bottom bar.
    private func zPath(offset: (Double, Double) = (0, 0), scale: Double = 1) -> [NormalizedPoint] {
        let corners = [(0.0, 0.0), (0.1, 0.0), (0.0, -0.1), (0.1, -0.1)]
        var points: [NormalizedPoint] = []
        for segment in 0..<3 {
            let start = corners[segment]
            let end = corners[segment + 1]
            for step in 0..<8 {
                let progress = Double(step) / 8
                points.append(
                    NormalizedPoint(
                        x: 0.4 + offset.0 + scale * (start.0 + (end.0 - start.0) * progress),
                        y: 0.6 + offset.1 + scale * (start.1 + (end.1 - start.1) * progress)
                    )
                )
            }
        }
        points.append(NormalizedPoint(x: 0.4 + offset.0 + scale * 0.1, y: 0.6 + offset.1 - scale * 0.1))
        return points
    }

    /// A Z in physical units of surface height, rotated about its start.
    private func physicalZ(rotation: Double) -> [(Double, Double)] {
        let corners = [(0.0, 0.0), (0.3, 0.0), (0.0, -0.2), (0.3, -0.2)]
        var points: [(Double, Double)] = []
        for segment in 0..<3 {
            for step in 0...8 {
                let progress = Double(step) / 8
                let x = corners[segment].0 + (corners[segment + 1].0 - corners[segment].0) * progress
                let y = corners[segment].1 + (corners[segment + 1].1 - corners[segment].1) * progress
                points.append((x * cos(rotation) - y * sin(rotation), x * sin(rotation) + y * cos(rotation)))
            }
        }
        return points
    }

    private func normalized(_ physical: [(Double, Double)], aspect: Double) -> [NormalizedPoint] {
        physical.map { NormalizedPoint(x: 0.4 + $0.0 / aspect, y: 0.65 + $0.1) }
    }
}
