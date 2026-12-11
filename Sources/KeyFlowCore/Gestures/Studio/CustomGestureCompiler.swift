import Foundation

public enum CustomGestureCompilationRejection: Equatable, Sendable {
    case invalid([CustomGestureValidationIssue])
    case duplicateIdentifier
    case collectionLimitExceeded(maximum: Int)
    case notQualified
    case qualificationVersionMismatch
    case runtimeSupportPending
}

public struct CompiledCustomGestureMetadata: Equatable, Sendable {
    public let action: ActionDefinition
    public let activation: CustomGestureActivation
    public let coexistence: CustomGestureCoexistence
    public let definitionRevision: Int
    public let translationDirection: GestureTranslationDirection?
}

public struct CustomGestureCompilationResult: Equatable, Sendable {
    public let snapshot: CompiledGestureSnapshot
    public let metadataByGestureID: [UUID: CompiledCustomGestureMetadata]
    public let rejections: [UUID: CustomGestureCompilationRejection]

    public var compiledCount: Int { snapshot.gestures.count }
}

public enum CustomGestureCompiler {
    public static func compile(
        _ definitions: [CustomGestureDefinition],
        generation: UInt64
    ) -> CustomGestureCompilationResult {
        guard definitions.count <= CompiledGestureSnapshot.maximumGestureCount else {
            let rejection = CustomGestureCompilationRejection.collectionLimitExceeded(
                maximum: CompiledGestureSnapshot.maximumGestureCount
            )
            var rejections: [UUID: CustomGestureCompilationRejection] = [:]
            for definition in definitions { rejections[definition.id] = rejection }
            return CustomGestureCompilationResult(
                snapshot: .empty,
                metadataByGestureID: [:],
                rejections: rejections
            )
        }

        let duplicateIDs = Set(
            Dictionary(grouping: definitions, by: \.id)
                .filter { $0.value.count > 1 }
                .keys
        )
        var compiled: [CompiledGesture] = []
        var metadata: [UUID: CompiledCustomGestureMetadata] = [:]
        var rejections: [UUID: CustomGestureCompilationRejection] = [:]

        for definition in definitions where definition.isEnabled {
            if duplicateIDs.contains(definition.id) {
                rejections[definition.id] = .duplicateIdentifier
                continue
            }
            let issues = CustomGestureValidator.validate(definition)
            guard issues.isEmpty else {
                rejections[definition.id] = .invalid(issues)
                continue
            }
            guard definition.qualification.state == .qualified else {
                rejections[definition.id] = .notQualified
                continue
            }
            guard definition.qualification.algorithmVersion == CustomGestureQualification.currentAlgorithmVersion else {
                rejections[definition.id] = .qualificationVersionMismatch
                continue
            }
            guard case let .supported(action)? = definition.action,
                let fingerRange = definition.fingerRange.closedRange
            else {
                rejections[definition.id] = .runtimeSupportPending
                continue
            }

            do {
                let stages = try definition.stages.map { stage in
                    guard let primitive = stage.compiledPrimitive else {
                        throw CompiledGestureValidationError.emptyStageSequence
                    }
                    return CompiledGestureStage(primitive: primitive)
                }
                let gesture = try CompiledGesture(
                    id: definition.id,
                    displayName: definition.displayName,
                    fingerCountRange: fingerRange,
                    initialZone: definition.stages[0].initialZone,
                    stages: stages,
                    userOrder: definition.userOrder
                )
                compiled.append(gesture)
                metadata[definition.id] = CompiledCustomGestureMetadata(
                    action: action,
                    activation: definition.activation,
                    coexistence: definition.coexistence,
                    definitionRevision: definition.revision,
                    translationDirection: translationDirection(in: definition)
                )
            } catch {
                rejections[definition.id] = .runtimeSupportPending
            }
        }

        do {
            return CustomGestureCompilationResult(
                snapshot: try CompiledGestureSnapshot(generation: generation, gestures: compiled),
                metadataByGestureID: metadata,
                rejections: rejections
            )
        } catch {
            return CustomGestureCompilationResult(
                snapshot: .empty,
                metadataByGestureID: [:],
                rejections: rejections
            )
        }
    }

    private static func translationDirection(
        in definition: CustomGestureDefinition
    ) -> GestureTranslationDirection? {
        guard definition.stages.count == 1,
            case let .translation(direction, _, _) = definition.stages[0].primitive
        else { return nil }
        return direction
    }

    /// Compiles only how `definition` recognizes contacts, exactly as the
    /// runtime would once it is enabled, qualified and given an action. Test
    /// Lab, sequence qualification and conflict analysis use this for drafts,
    /// edits awaiting a retest and gestures without an action. Returns nil
    /// when the recognizer itself is invalid or unsupported.
    public static func compileRecognition(
        of definition: CustomGestureDefinition,
        generation: UInt64 = 1
    ) -> CompiledGesture? {
        guard definition.qualification.state != .unsupported else { return nil }
        var candidate = definition
        candidate.isEnabled = true
        candidate.qualification = CustomGestureQualification(state: .qualified)
        candidate.action = .supported(placeholderAction(for: definition.activation))
        return compile([candidate], generation: generation).snapshot.gestures.first
    }

    /// A value-free action the catalog accepts for `activation`. It is never
    /// executed; it only lets the full compile path run for recognition.
    static func placeholderAction(for activation: CustomGestureActivation) -> ActionDefinition {
        let kind =
            CustomGestureActionCatalog.compatibleActions(for: activation).first {
                ActionCatalog.descriptor(for: $0).argument == .none
            }
            ?? .toggleMute
        return ActionDefinition(kind: kind, value: "")
    }
}

extension CustomGestureStage {
    /// The single mapping from a persisted stage to its runtime primitive,
    /// shared by derivation and compilation.
    var compiledPrimitive: CompiledGesturePrimitive? {
        switch primitive {
        case let .tap(maximumMovement):
            .tap(maximumDuration: maximumDuration, maximumMovement: maximumMovement)
        case let .physicalClick(maximumMovement):
            .physicalClick(maximumDuration: maximumDuration, maximumMovement: maximumMovement)
        case let .hold(minimumDuration, maximumMovement):
            .hold(
                minimumDuration: minimumDuration,
                maximumMovement: maximumMovement,
                maximumDuration: maximumDuration
            )
        case let .translation(direction, activationDistance, alignment):
            .translation(
                direction: direction,
                activationDistance: activationDistance,
                minimumDirectionalAlignment: alignment,
                maximumDuration: maximumDuration
            )
        case let .scale(direction, activationDelta):
            .scale(
                direction: direction,
                activationDelta: activationDelta,
                maximumDuration: maximumDuration
            )
        case let .rotation(direction, activationRadians):
            .rotation(
                direction: direction,
                activationRadians: activationRadians,
                maximumDuration: maximumDuration
            )
        case let .zone(end):
            .zone(start: initialZone, end: end)
        case let .contactSequence(releaseOrder):
            .contactSequence(
                releaseOrder: releaseOrder,
                maximumDuration: maximumDuration
            )
        case let .shape(template):
            .shape(template: template, maximumDuration: maximumDuration)
        case .unsupported:
            nil
        }
    }
}
