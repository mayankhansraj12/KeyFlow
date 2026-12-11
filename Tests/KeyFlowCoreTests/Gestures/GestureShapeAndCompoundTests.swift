import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Shape and compound gestures")
struct GestureShapeAndCompoundTests {
    @Test("Shape templates are deterministic, bounded, and honor invariance choices")
    func shapeTemplateDerivation() throws {
        let base = lShape()
        let examples = [
            base,
            transform(base, scale: 0.72, rotation: 0.42, offset: (0.08, 0.14)),
            transform(base, scale: 0.84, rotation: -0.31, offset: (0.13, 0.3)),
        ]

        let first = try GestureShapeTemplateBuilder.derive(
            examples: examples,
            isScaleInvariant: true,
            isRotationInvariant: true
        )
        let second = try GestureShapeTemplateBuilder.derive(
            examples: examples,
            isScaleInvariant: true,
            isRotationInvariant: true
        )
        let translatedAndRotated = transform(
            base,
            scale: 0.63,
            rotation: 0.78,
            offset: (0.19, 0.08)
        )

        #expect(first == second)
        #expect(first.points.count == GestureShapeTemplate.maximumPointCount)
        #expect(GestureShapeMatcher.matches(path: translatedAndRotated, template: first))
        #expect(!GestureShapeMatcher.matches(path: Array(base.reversed()), template: first))
        let matchingAssessment = try #require(
            GestureShapeMatcher.assess(path: translatedAndRotated, template: first)
        )
        let missAssessment = try #require(
            GestureShapeMatcher.assess(path: Array(base.reversed()), template: first)
        )
        #expect(matchingAssessment.didMatch)
        #expect(matchingAssessment.similarity >= matchingAssessment.requiredSimilarity)
        #expect(!missAssessment.didMatch)
        #expect(missAssessment.similarity < missAssessment.requiredSimilarity)

        let orientationSensitive = try GestureShapeTemplateBuilder.derive(
            examples: [base, lShape(yOffset: 0.002), lShape(yOffset: -0.002)],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        #expect(
            !GestureShapeMatcher.matches(
                path: transform(base, scale: 0.7, rotation: 0.7, offset: (0.18, 0.1)),
                template: orientationSensitive
            )
        )
    }

    @Test("Rotation-invariant paths match at every tested angle and position")
    func fullCircleRotationInvariance() throws {
        let base = lShape()
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [base, lShape(yOffset: 0.002), lShape(yOffset: -0.002)],
            isScaleInvariant: true,
            isRotationInvariant: true,
            requiredSimilarity: 0.82
        )
        let angles = [
            0.0, Double.pi / 12, Double.pi / 2, Double.pi,
            Double.pi * 3 / 2, Double.pi * 23 / 12,
        ]

        for angle in angles {
            let candidate = transform(
                base,
                scale: 0.35,
                rotation: angle,
                offset: (0.5, 0.5)
            )
            let assessment = try #require(
                GestureShapeMatcher.assess(path: candidate, template: template)
            )
            #expect(assessment.didMatch, "Expected a match at \(angle) radians")
            #expect(assessment.similarity >= 0.82)
            #expect(abs(assessment.requiredSimilarity - 0.82) < 0.000_001)
        }

        let reversed = transform(
            Array(base.reversed()),
            scale: 0.35,
            rotation: Double.pi / 3,
            offset: (0.5, 0.5)
        )
        #expect(!GestureShapeMatcher.matches(path: reversed, template: template))
    }

    @Test("Per-shape match requirements preserve exact one-to-one-hundred percent values")
    func exactMatchRequirement() throws {
        let base = lShape()

        for percentage in [1.0, 72.0, 100.0] {
            let template = try GestureShapeTemplateBuilder.derive(
                examples: [base, base, base],
                isScaleInvariant: true,
                isRotationInvariant: true,
                requiredSimilarity: percentage / 100
            )
            #expect(abs(template.requiredSimilarity * 100 - percentage) < 0.000_001)
        }
    }

    @Test("A saved shape can be broadened without re-teaching but discarded constraints cannot be restored")
    func shapeTemplateEditing() throws {
        let base = lShape()
        let taught = try GestureShapeTemplateBuilder.derive(
            examples: [base, lShape(yOffset: 0.002), lShape(yOffset: -0.002)],
            isScaleInvariant: false,
            isRotationInvariant: false
        )
        let flexible = try taught.broadened(
            isScaleInvariant: true,
            isRotationInvariant: true
        )
        let transformed = transform(
            base,
            scale: 0.62,
            rotation: 0.7,
            offset: (0.18, 0.08)
        )

        #expect(flexible.isScaleInvariant)
        #expect(flexible.isRotationInvariant)
        #expect(GestureShapeMatcher.matches(path: transformed, template: flexible))
        #expect(throws: GestureShapeTemplateEditError.cannotRestoreTaughtScale) {
            try flexible.broadened(
                isScaleInvariant: false,
                isRotationInvariant: true
            )
        }
    }

    @Test("Shape recognition waits for release and rejects a different path")
    func shapeRecognizerLifecycle() throws {
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [lShape(), lShape(yOffset: 0.003), lShape(yOffset: -0.003)],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        var recognizer = ShapeGestureRecognizer(
            fingerCount: 4,
            template: template,
            maximumDuration: 2
        )
        let path = lShape()
        for (index, point) in path.enumerated() {
            let evaluation = recognizer.update(
                feature(
                    sequence: UInt64(index + 1),
                    elapsed: Double(index) * 0.02,
                    centroid: point
                )
            )
            #expect(evaluation.status == .possible)
            #expect(evaluation.progress == 0)
        }
        let released = recognizer.update(
            feature(
                sequence: UInt64(path.count + 1),
                elapsed: 0.8,
                contactCount: 0,
                centroid: try #require(path.last)
            )
        )

        #expect(released.status == .ended)

        var mismatch = ShapeGestureRecognizer(fingerCount: 4, template: template)
        let reversed = Array(path.reversed())
        for (index, point) in reversed.enumerated() {
            _ = mismatch.update(
                feature(
                    sequence: UInt64(index + 1),
                    elapsed: Double(index) * 0.02,
                    centroid: point
                )
            )
        }
        let failure = mismatch.update(
            feature(
                sequence: UInt64(reversed.count + 1),
                elapsed: 0.8,
                contactCount: 0,
                centroid: try #require(reversed.last)
            )
        )
        #expect(failure.failure == .shapeMismatch)
    }

    @Test("Distinct shape templates do not produce a blanket static conflict")
    func distinctShapeConflictAnalysis() throws {
        let forward = try GestureShapeTemplateBuilder.derive(
            examples: [lShape(), lShape(yOffset: 0.002), lShape(yOffset: -0.002)],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        let reversed = try GestureShapeTemplateBuilder.derive(
            examples: [
                Array(lShape().reversed()),
                Array(lShape(yOffset: 0.002).reversed()),
                Array(lShape(yOffset: -0.002).reversed()),
            ],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        let candidate = try CompiledGesture(
            displayName: "Forward L",
            fingerCountRange: 4...4,
            primitive: .shape(template: forward, maximumDuration: 2)
        )
        let existing = try CompiledGesture(
            displayName: "Reverse L",
            fingerCountRange: 4...4,
            primitive: .shape(template: reversed, maximumDuration: 2)
        )

        #expect(!GestureShapeMatcher.templatesCanOverlap(forward, reversed))
        #expect(
            GestureConflictAnalyzer.analyze(
                candidate,
                customGestures: [existing],
                reservations: []
            ).outcome == .qualified
        )
    }

    @Test("Shape templates in different transform spaces warn without blocking")
    func mixedShapeFlexibilityConflict() throws {
        let base = lShape()
        let taught = try GestureShapeTemplateBuilder.derive(
            examples: [base, lShape(yOffset: 0.002), lShape(yOffset: -0.002)],
            isScaleInvariant: false,
            isRotationInvariant: false
        )
        let flexible = try taught.broadened(
            isScaleInvariant: true,
            isRotationInvariant: true
        )
        let candidate = try CompiledGesture(
            displayName: "Flexible L",
            fingerCountRange: 4...4,
            primitive: .shape(template: flexible, maximumDuration: 2)
        )
        let existing = try CompiledGesture(
            displayName: "Taught L",
            fingerCountRange: 4...4,
            primitive: .shape(template: taught, maximumDuration: 2)
        )

        let report = GestureConflictAnalyzer.analyze(
            candidate,
            customGestures: [existing],
            reservations: []
        )

        #expect(report.outcome == .allowedWithWarning)
        #expect(report.conflicts.first?.title == "Possible interaction")
    }

    @Test("Recorded shape examples derive a portable persisted definition")
    func recordedShapeDerivation() throws {
        let examples = [
            recordingExample(points: lShape()),
            recordingExample(points: lShape(yOffset: 0.002)),
            recordingExample(points: lShape(yOffset: -0.002)),
            recordingExample(points: lShape(yOffset: 0.001)),
            recordingExample(points: lShape(yOffset: -0.001)),
        ]
        let derived = try GestureDefinitionDeriver.derive(
            displayName: "Four-Finger L",
            intent: .shape(isScaleInvariant: true, isRotationInvariant: false),
            fingerCount: 4,
            positiveExamples: examples,
            shapeRequiredSimilarity: 0.73
        )
        let data = try JSONEncoder().encode(derived.definition)
        let decoded = try JSONDecoder().decode(CustomGestureDefinition.self, from: data)

        #expect(decoded == derived.definition)
        #expect(derived.compiledGesture.stages.count == 1)
        #expect(
            derived.definition.stages.first?.maximumDuration
                == CustomGestureValidator.maximumStageDuration
        )
        if case let .shape(template, _) = derived.compiledGesture.primitive {
            #expect(template.points.count == GestureShapeTemplate.maximumPointCount)
            #expect(abs(template.requiredSimilarity - 0.73) < 0.000_001)
        } else {
            Issue.record("Expected a compiled shape primitive")
        }

        var qualified = decoded
        qualified.isEnabled = true
        qualified.action = .supported(ActionDefinition(kind: .toggleMute, value: ""))
        qualified.qualification = CustomGestureQualification(
            state: .qualified,
            testedSampleCount: 6,
            qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        #expect(CustomGestureCompiler.compile([qualified], generation: 2).compiledCount == 1)
    }

    @Test("Malformed stored shape templates are preserved as disabled unsupported definitions")
    func malformedShapeFailsClosed() throws {
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [lShape(), lShape(yOffset: 0.002), lShape(yOffset: -0.002)],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        let candidate = definition(stages: [CustomGestureStage(primitive: .shape(template))])
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(candidate)) as? [String: Any]
        )
        var stages = try #require(object["stages"] as? [[String: Any]])
        var primitive = try #require(stages[0]["primitive"] as? [String: Any])
        var storedTemplate = try #require(primitive["template"] as? [String: Any])
        storedTemplate["points"] = []
        primitive["template"] = storedTemplate
        stages[0]["primitive"] = primitive
        object["stages"] = stages

        let decoded = try JSONDecoder().decode(
            CustomGestureDefinition.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        #expect(!decoded.isEnabled)
        #expect(decoded.qualification.state == .unsupported)
        #expect(CustomGestureCompiler.compile([decoded], generation: 3).compiledCount == 0)
    }

    @Test("A hold followed by a direction uses a stage-relative baseline")
    func holdThenMove() throws {
        let stages = [
            CompiledGestureStage(
                primitive: .hold(
                    minimumDuration: 0.2,
                    maximumMovement: 0.03,
                    maximumDuration: 0.5
                )
            ),
            CompiledGestureStage(
                primitive: .translation(
                    direction: .right,
                    activationDistance: 0.05,
                    minimumDirectionalAlignment: 0.85,
                    maximumDuration: 0.5
                )
            ),
        ]
        var recognizer = CompoundGestureRecognizer(fingerCount: 4, stages: stages)

        #expect(recognizer.update(feature(sequence: 1, elapsed: 0)).status == .possible)
        let advanced = recognizer.update(feature(sequence: 2, elapsed: 0.22))
        #expect(advanced.status == .possible)
        #expect(recognizer.currentStageIndex == 1)
        #expect(
            recognizer.update(
                feature(sequence: 3, elapsed: 0.28, translation: (0.02, 0))
            ).status == .possible
        )
        #expect(
            recognizer.update(
                feature(sequence: 4, elapsed: 0.34, translation: (0.08, 0))
            ).status == .committed
        )
        #expect(
            recognizer.update(
                feature(
                    sequence: 5,
                    elapsed: 0.4,
                    contactCount: 0,
                    translation: (0.08, 0)
                )
            ).status == .ended
        )
    }

    @Test("Two-axis stages rebase instead of leaking the first direction")
    func rightThenUp() {
        let stages = [
            CompiledGestureStage(
                primitive: .translation(
                    direction: .right,
                    activationDistance: 0.05,
                    minimumDirectionalAlignment: 0.85,
                    maximumDuration: 0.5
                )
            ),
            CompiledGestureStage(
                primitive: .translation(
                    direction: .up,
                    activationDistance: 0.05,
                    minimumDirectionalAlignment: 0.85,
                    maximumDuration: 0.5
                )
            ),
        ]
        var recognizer = CompoundGestureRecognizer(fingerCount: 4, stages: stages)

        _ = recognizer.update(feature(sequence: 1, elapsed: 0))
        #expect(
            recognizer.update(
                feature(sequence: 2, elapsed: 0.1, translation: (0.06, 0))
            ).status == .possible
        )
        #expect(
            recognizer.update(
                feature(sequence: 3, elapsed: 0.2, translation: (0.06, 0.07))
            ).status == .committed
        )
    }

    @Test("Compound validation rejects impossible release and stationary stage orders")
    func compoundValidation() throws {
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [lShape(), lShape(yOffset: 0.002), lShape(yOffset: -0.002)],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        let invalid = definition(
            stages: [
                CustomGestureStage(primitive: .shape(template)),
                CustomGestureStage(
                    primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03)
                ),
            ]
        )
        let issues = CustomGestureValidator.validate(invalid)

        #expect(issues.contains(.nonFinalStageRequiresRelease(index: 0)))
        #expect(issues.contains(.movementSensitiveStageMustBeFirst(index: 1)))
        #expect(CustomGestureCompiler.compile([invalid], generation: 1).compiledCount == 0)

        let tooMany = definition(
            stages: (0..<4).map { _ in
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.05,
                        minimumDirectionalAlignment: 0.85
                    )
                )
            }
        )
        #expect(
            CustomGestureValidator.validate(tooMany).contains(
                .tooManyStages(maximum: CustomGestureDefinition.maximumStageCount)
            )
        )
    }

    @Test("A qualified compound definition compiles all stages without partial execution")
    func compoundCompilation() {
        let candidate = definition(
            stages: [
                CustomGestureStage(
                    primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03),
                    maximumDuration: 0.6
                ),
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.05,
                        minimumDirectionalAlignment: 0.85
                    ),
                    maximumDuration: 0.6
                ),
            ]
        )
        let result = CustomGestureCompiler.compile([candidate], generation: 4)

        #expect(result.compiledCount == 1)
        #expect(result.snapshot.gestures.first?.stages.count == 2)
        #expect(result.metadataByGestureID[candidate.id]?.activation == .staged)
    }

    @Test("Compound stages fail on wrong order, timeout, invalid configuration, and cancellation")
    func compoundTerminalPaths() {
        let stages = [
            CompiledGestureStage(
                primitive: .translation(
                    direction: .right,
                    activationDistance: 0.05,
                    minimumDirectionalAlignment: 0.85,
                    maximumDuration: 0.3
                )
            ),
            CompiledGestureStage(
                primitive: .translation(
                    direction: .up,
                    activationDistance: 0.05,
                    minimumDirectionalAlignment: 0.85,
                    maximumDuration: 0.3
                )
            ),
        ]
        var wrongOrder = CompoundGestureRecognizer(fingerCount: 4, stages: stages)
        let wrong = wrongOrder.update(
            feature(sequence: 1, elapsed: 0.1, translation: (-0.08, 0))
        )
        #expect(wrong.failure == .directionMismatch)
        #expect(wrongOrder.update(feature(sequence: 2, elapsed: 0.2)).status == .failed)

        var timeout = CompoundGestureRecognizer(fingerCount: 4, stages: stages)
        let timedOut = timeout.update(feature(sequence: 1, elapsed: 0.4))
        #expect(timedOut.failure == .durationExceeded)

        var cancelled = CompoundGestureRecognizer(fingerCount: 4, stages: stages)
        _ = cancelled.update(feature(sequence: 1, elapsed: 0.05))
        #expect(cancelled.cancel().status == .cancelled)
        #expect(cancelled.update(feature(sequence: 2, elapsed: 0.1)).status == .cancelled)

        var invalid = CompoundGestureRecognizer(fingerCount: 4, stages: [])
        #expect(
            invalid.update(feature(sequence: 1, elapsed: 0.1)).failure
                == .stageCannotContinue(index: 0)
        )
    }

    @Test("Shape capture remains bounded and within the recognition budget")
    func performanceBudgetShapeCapture() throws {
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [lShape(), lShape(yOffset: 0.002), lShape(yOffset: -0.002)],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        var recognizer = ShapeGestureRecognizer(fingerCount: 4, template: template)
        let left = feature(sequence: 1, elapsed: 0.1, centroid: NormalizedPoint(x: 0.3, y: 0.4))
        let right = feature(sequence: 2, elapsed: 0.1, centroid: NormalizedPoint(x: 0.7, y: 0.6))
        let start = ContinuousClock.now

        for index in 0..<10_000 {
            _ = recognizer.update(index.isMultiple(of: 2) ? left : right)
        }

        #expect(recognizer.capturedPointCount <= ShapeGestureRecognizer.maximumCapturedPointCount)
        #expect(ContinuousClock.now - start < wallClockBudget(.milliseconds(250)))
    }

    private func definition(stages: [CustomGestureStage]) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: "Compound",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: stages,
            activation: stages.count > 1 ? .staged : .discrete,
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }

    private func recordingExample(points: [NormalizedPoint]) -> GestureRecordingExample {
        var samples = points.enumerated().map { index, point in
            GestureRecordedFeature(
                feature(
                    sequence: UInt64(index + 1),
                    elapsed: Double(index) * 0.02,
                    centroid: point,
                    translation: (
                        point.x - (points.first?.x ?? point.x),
                        point.y - (points.first?.y ?? point.y)
                    )
                )
            )
        }
        if let last = points.last {
            samples.append(
                GestureRecordedFeature(
                    feature(
                        sequence: UInt64(points.count + 1),
                        elapsed: Double(points.count) * 0.02,
                        contactCount: 0,
                        centroid: last,
                        translation: (
                            last.x - (points.first?.x ?? last.x),
                            last.y - (points.first?.y ?? last.y)
                        )
                    )
                )
            )
        }
        return GestureRecordingExample(fingerCount: 4, samples: samples)
    }

    private func feature(
        sequence: UInt64,
        elapsed: TimeInterval,
        contactCount: Int = 4,
        centroid: NormalizedPoint = NormalizedPoint(x: 0.5, y: 0.5),
        translation: (Double, Double) = (0, 0),
        scale: Double = 1,
        rotation: Double = 0,
        stationaryDuration: TimeInterval = 0
    ) -> GestureFeatureVector {
        let movement = hypot(translation.0, translation.1)
        let placementOrder = [1, 2, 3, 4]
        return GestureFeatureVector(
            sequence: sequence,
            elapsed: elapsed,
            contactCount: contactCount,
            identityStayedStable: true,
            centroid: centroid,
            translation: NormalizedVector(x: translation.0, y: translation.1),
            centroidDelta: .zero,
            centroidVelocity: .zero,
            maximumContactMovement: movement,
            spread: contactCount == 0 ? 0 : scale,
            scale: scale,
            rotationRadians: rotation,
            bounds: NormalizedBounds(minimum: centroid, maximum: centroid),
            principalAxis: .stationary,
            initialZone: .center,
            currentZone: .center,
            placementOrder: placementOrder,
            releaseOrder: contactCount == 0 ? placementOrder : [],
            stationaryDuration: stationaryDuration
        )
    }

    private func lShape(yOffset: Double = 0) -> [NormalizedPoint] {
        [
            NormalizedPoint(x: 0.2, y: 0.2 + yOffset),
            NormalizedPoint(x: 0.32, y: 0.2 + yOffset),
            NormalizedPoint(x: 0.44, y: 0.2 + yOffset),
            NormalizedPoint(x: 0.56, y: 0.2 + yOffset),
            NormalizedPoint(x: 0.68, y: 0.2 + yOffset),
            NormalizedPoint(x: 0.8, y: 0.2 + yOffset),
            NormalizedPoint(x: 0.8, y: 0.32 + yOffset),
            NormalizedPoint(x: 0.8, y: 0.44 + yOffset),
            NormalizedPoint(x: 0.8, y: 0.56 + yOffset),
            NormalizedPoint(x: 0.8, y: 0.68 + yOffset),
            NormalizedPoint(x: 0.8, y: 0.78 + yOffset),
        ]
    }

    private func transform(
        _ points: [NormalizedPoint],
        scale: Double,
        rotation: Double,
        offset: (Double, Double)
    ) -> [NormalizedPoint] {
        guard let first = points.first else { return [] }
        let cosine = cos(rotation)
        let sine = sin(rotation)
        return points.map { point in
            let x = (point.x - first.x) * scale
            let y = (point.y - first.y) * scale
            return NormalizedPoint(
                x: offset.0 + x * cosine - y * sine,
                y: offset.1 + x * sine + y * cosine
            )
        }
    }
}
