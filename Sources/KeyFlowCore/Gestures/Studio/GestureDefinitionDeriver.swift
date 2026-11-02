import Foundation

public enum GestureRecordingIntent: Equatable, Sendable {
    case tap
    case physicalClick
    case hold
    case translation(GestureTranslationDirection)
    case scale(GestureScaleDirection)
    case rotation(GestureRotationDirection)
    case contactSequence
    case shape(isScaleInvariant: Bool, isRotationInvariant: Bool)
}

public enum GestureDerivationError: Error, Equatable, Sendable {
    case insufficientExamples(required: Int)
    case inconsistentFingerCount
    case incompleteExample
    case exampleDoesNotMatchIntent(index: Int)
    case initialZoneMismatch(index: Int, expected: GestureSurfaceZone)
    case earlyReservationRequiresInitialZone
    case inconsistentContactSequence
    case shapeTemplate(GestureShapeTemplateError)
    case invalidDerivedDefinition
}

public struct DerivedCustomGesture: Equatable, Sendable {
    public let definition: CustomGestureDefinition
    public let compiledGesture: CompiledGesture
}

public enum GestureDefinitionDeriver {
    public static let requiredSimpleExampleCount = 3
    public static let requiredComplexExampleCount = 5

    public static func requiredExampleCount(for intent: GestureRecordingIntent) -> Int {
        switch intent {
        case .shape: requiredComplexExampleCount
        case .tap, .physicalClick, .hold, .translation, .scale, .rotation, .contactSequence:
            requiredSimpleExampleCount
        }
    }

    public static func derive(
        displayName: String,
        intent: GestureRecordingIntent,
        fingerCount: Int,
        positiveExamples: [GestureRecordingExample],
        activation: CustomGestureActivation = .discrete,
        coexistence: CustomGestureCoexistence = .lateSuppression,
        initialZone requestedInitialZone: GestureSurfaceZone? = nil,
        shapeRequiredSimilarity: Double? = nil,
        definitionID: UUID = UUID(),
        revision: Int = 0,
        userOrder: Int = 0
    ) throws -> DerivedCustomGesture {
        let requiredCount = requiredExampleCount(for: intent)
        guard positiveExamples.count >= requiredCount else {
            throw GestureDerivationError.insufficientExamples(required: requiredCount)
        }
        guard positiveExamples.allSatisfy({ $0.fingerCount == fingerCount }) else {
            throw GestureDerivationError.inconsistentFingerCount
        }
        if coexistence == .earlyReservation, requestedInitialZone == nil {
            throw GestureDerivationError.earlyReservationRequiresInitialZone
        }
        // Geometry is derived from the last frame with every finger down; a
        // natural staggered release must not inflate translation or scale.
        let fullContactSamples = try positiveExamples.enumerated().map { index, example in
            guard let terminal = example.terminalSample,
                terminal.contactCount == 0,
                let fullContact = example.finalFullContactSample
            else { throw GestureDerivationError.incompleteExample }
            let evaluation = GestureExampleIntentEvaluator.evaluate(
                example,
                intent: intent,
                expectedFingerCount: fingerCount,
                requiredInitialZone: requestedInitialZone
            )
            if case .initialZoneMismatch = evaluation.issue, let requestedInitialZone {
                throw GestureDerivationError.initialZoneMismatch(
                    index: index,
                    expected: requestedInitialZone
                )
            }
            guard evaluation.isAccepted else {
                throw GestureDerivationError.exampleDoesNotMatchIntent(index: index)
            }
            return fullContact
        }
        let maximumDuration = min(
            max(percentile(positiveExamples.map(\.duration), 0.95) + 0.2, 0.15),
            CustomGestureValidator.maximumStageDuration
        )
        let stageMaximumDuration =
            if case .shape = intent {
                CustomGestureValidator.maximumStageDuration
            } else {
                maximumDuration
            }
        let primitive: CustomGesturePrimitive
        do {
            primitive = try derivedPrimitive(
                intent: intent,
                fullContactSamples: fullContactSamples,
                examples: positiveExamples,
                shapeRequiredSimilarity: shapeRequiredSimilarity
            )
        } catch let error as GestureShapeTemplateError {
            throw GestureDerivationError.shapeTemplate(error)
        }
        let initialZone = requestedInitialZone
        let definition = CustomGestureDefinition(
            id: definitionID,
            isEnabled: false,
            displayName: displayName,
            fingerRange: CustomGestureFingerRange(minimum: fingerCount, maximum: fingerCount),
            stages: [
                CustomGestureStage(
                    primitive: primitive,
                    initialZone: initialZone,
                    maximumDuration: stageMaximumDuration
                )
            ],
            activation: activation,
            coexistence: coexistence,
            qualification: .draft,
            revision: revision,
            userOrder: userOrder
        )
        guard CustomGestureValidator.validate(definition).isEmpty,
            let range = definition.fingerRange.closedRange,
            let compiledPrimitive = definition.stages[0].compiledPrimitive
        else { throw GestureDerivationError.invalidDerivedDefinition }
        let compiled = try CompiledGesture(
            id: definition.id,
            displayName: definition.displayName,
            fingerCountRange: range,
            initialZone: initialZone,
            primitive: compiledPrimitive
        )
        return DerivedCustomGesture(definition: definition, compiledGesture: compiled)
    }

    private static func derivedPrimitive(
        intent: GestureRecordingIntent,
        fullContactSamples: [GestureRecordedFeature],
        examples: [GestureRecordingExample],
        shapeRequiredSimilarity: Double?
    ) throws -> CustomGesturePrimitive {
        // Movement limits cover the whole lifecycle because the runtime checks
        // every frame until release, including lift frames.
        let movements = examples.compactMap(\.finalActiveSample).map(\.maximumContactMovement)
        switch intent {
        case .tap:
            let movement = percentile(movements, 0.95) + 0.008
            return .tap(maximumMovement: min(max(movement, 0.012), 0.12))
        case .physicalClick:
            let movement = percentile(movements, 0.95) + 0.008
            return .physicalClick(maximumMovement: min(max(movement, 0.012), 0.12))
        case .hold:
            let stationaryDurations = examples.map { $0.fullContactSamples.map(\.stationaryDuration).max() ?? 0 }
            let minimumDuration = min(max(percentile(stationaryDurations, 0.1) * 0.8, 0.15), 4)
            let movement = percentile(movements, 0.95) + 0.008
            return .hold(
                minimumDuration: minimumDuration,
                maximumMovement: min(max(movement, 0.012), 0.12)
            )
        case let .translation(direction):
            let distances = fullContactSamples.map(\.translation.magnitude)
            // The runtime judges direction in physical proportions; learn it the same way.
            let alignments = fullContactSamples.map {
                direction.alignment(
                    with: GestureSurfaceAspect.physical($0.translation, ratio: $0.surfaceAspectRatio)
                )
            }
            return .translation(
                direction: direction,
                activationDistance: min(max(percentile(distances, 0.1) * 0.7, 0.008), 0.3),
                minimumDirectionalAlignment: min(max(percentile(alignments, 0.1) - 0.05, 0.55), 0.95)
            )
        case let .scale(direction):
            let deltas = fullContactSamples.map { abs($0.scale - 1) }
            return .scale(
                direction: direction,
                activationDelta: min(max(percentile(deltas, 0.1) * 0.7, 0.03), 0.7)
            )
        case let .rotation(direction):
            let rotations = fullContactSamples.map { abs($0.rotationRadians) }
            return .rotation(
                direction: direction,
                activationRadians: min(max(percentile(rotations, 0.1) * 0.7, 0.05), .pi)
            )
        case .contactSequence:
            guard let expected = examples.first?.terminalSample?.releaseOrder,
                examples.allSatisfy({ $0.terminalSample?.releaseOrder == expected })
            else { throw GestureDerivationError.inconsistentContactSequence }
            return .contactSequence(releaseOrder: expected)
        case let .shape(isScaleInvariant, isRotationInvariant):
            let paths = examples.map { $0.fullContactSamples.map(\.centroid) }
            return .shape(
                try GestureShapeTemplateBuilder.derive(
                    examples: paths,
                    isScaleInvariant: isScaleInvariant,
                    isRotationInvariant: isRotationInvariant,
                    requiredSimilarity: shapeRequiredSimilarity,
                    surfaceAspectRatio: examples.first?.samples.first?.surfaceAspectRatio
                        ?? GestureSurfaceAspect.square
                )
            )
        }
    }

    private static func percentile(_ values: [Double], _ percentile: Double) -> Double {
        let sorted = values.filter(\.isFinite).sorted()
        guard !sorted.isEmpty else { return 0 }
        let position = min(max(percentile, 0), 1) * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        guard lower != upper else { return sorted[lower] }
        let fraction = position - Double(lower)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * fraction
    }
}
