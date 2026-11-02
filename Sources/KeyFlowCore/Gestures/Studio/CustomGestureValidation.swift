import Foundation

public enum CustomGestureValidationIssue: Equatable, Sendable {
    case unsupportedDefinitionVersion(Int)
    case emptyName
    case nameTooLong(maximum: Int)
    case unsupportedFingerRange
    case emptyStageSequence
    case tooManyStages(maximum: Int)
    case invalidStageDuration(index: Int)
    case unsupportedPrimitive(index: Int, kind: String)
    case invalidPrimitiveParameters(index: Int)
    case missingAction
    case unsupportedAction(String)
    case missingActionValue(ActionKind)
    case incompatibleAction(CustomGestureActionCompatibilityIssue)
    case invalidRevision
    case invalidUserOrder
    case activationDoesNotMatchStages
    case nonFinalStageRequiresRelease(index: Int)
    case movementSensitiveStageMustBeFirst(index: Int)
    case earlyReservationRequiresExactFingerCount
    case earlyReservationRequiresInitialZone
}

public enum CustomGestureValidator {
    public static let maximumNameLength = 80
    public static let maximumStageDuration: TimeInterval = 8

    public static func validate(_ definition: CustomGestureDefinition) -> [CustomGestureValidationIssue] {
        var issues: [CustomGestureValidationIssue] = []
        if definition.definitionVersion != CustomGestureDefinition.currentDefinitionVersion {
            issues.append(.unsupportedDefinitionVersion(definition.definitionVersion))
        }
        let trimmedName = definition.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty { issues.append(.emptyName) }
        if trimmedName.count > maximumNameLength { issues.append(.nameTooLong(maximum: maximumNameLength)) }
        if definition.fingerRange.closedRange == nil { issues.append(.unsupportedFingerRange) }
        if definition.activation == .continuousOneAxis,
            definition.fingerRange.minimum < 4
        {
            issues.append(.unsupportedFingerRange)
        }
        if definition.activation == .continuousTwoAxis,
            definition.fingerRange.minimum < 4
        {
            issues.append(.unsupportedFingerRange)
        }
        if definition.coexistence == .earlyReservation,
            definition.fingerRange.minimum < 3
        {
            issues.append(.unsupportedFingerRange)
        }
        if definition.stages.isEmpty { issues.append(.emptyStageSequence) }
        if definition.stages.count > CustomGestureDefinition.maximumStageCount {
            issues.append(.tooManyStages(maximum: CustomGestureDefinition.maximumStageCount))
        }
        if definition.revision < 0 { issues.append(.invalidRevision) }
        if !(0...10_000).contains(definition.userOrder) { issues.append(.invalidUserOrder) }
        if !supportsActivation(definition) {
            issues.append(.activationDoesNotMatchStages)
        }
        if definition.coexistence == .earlyReservation {
            if definition.fingerRange.minimum != definition.fingerRange.maximum {
                issues.append(.earlyReservationRequiresExactFingerCount)
            }
            if definition.stages.first?.initialZone == nil {
                issues.append(.earlyReservationRequiresInitialZone)
            }
        }

        for (index, stage) in definition.stages.enumerated() {
            if !stage.maximumDuration.isFinite || !(0.05...maximumStageDuration).contains(stage.maximumDuration) {
                issues.append(.invalidStageDuration(index: index))
            }
            validate(stage.primitive, at: index, into: &issues)
            if index < definition.stages.count - 1, stage.primitive.requiresReleaseToCommit {
                issues.append(.nonFinalStageRequiresRelease(index: index))
            }
            if index > 0, stage.primitive.isMovementSensitiveStationaryPrimitive {
                issues.append(.movementSensitiveStageMustBeFirst(index: index))
            }
            if case let .hold(minimumDuration, _) = stage.primitive,
                minimumDuration > stage.maximumDuration
            {
                issues.append(.invalidPrimitiveParameters(index: index))
            }
            if definition.fingerRange.minimum < 2 {
                switch stage.primitive {
                case .scale, .rotation, .contactSequence:
                    issues.append(.invalidPrimitiveParameters(index: index))
                case .tap, .physicalClick, .hold, .translation, .zone, .shape, .unsupported:
                    break
                }
            }
        }

        switch definition.action {
        case nil:
            if definition.isEnabled { issues.append(.missingAction) }
        case let .unsupported(kind):
            issues.append(.unsupportedAction(kind))
        case let .supported(action):
            if action.kind.requiresValue,
                action.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                issues.append(.missingActionValue(action.kind))
            }
            if let issue = CustomGestureActionCatalog.validate(
                action,
                activation: definition.activation
            ) {
                issues.append(.incompatibleAction(issue))
            }
        }
        return issues
    }

    private static func validate(
        _ primitive: CustomGesturePrimitive,
        at index: Int,
        into issues: inout [CustomGestureValidationIssue]
    ) {
        switch primitive {
        case let .tap(maximumMovement):
            if !isUnitValue(maximumMovement) { issues.append(.invalidPrimitiveParameters(index: index)) }
        case let .physicalClick(maximumMovement):
            if !isUnitValue(maximumMovement) { issues.append(.invalidPrimitiveParameters(index: index)) }
        case let .hold(minimumDuration, maximumMovement):
            if !minimumDuration.isFinite || !(0.05...maximumStageDuration).contains(minimumDuration)
                || !isUnitValue(maximumMovement)
            {
                issues.append(.invalidPrimitiveParameters(index: index))
            }
        case let .translation(_, activationDistance, alignment):
            if !isUnitValue(activationDistance) || !alignment.isFinite || !(0.5...1).contains(alignment) {
                issues.append(.invalidPrimitiveParameters(index: index))
            }
        case let .scale(_, activationDelta):
            if !isUnitValue(activationDelta) { issues.append(.invalidPrimitiveParameters(index: index)) }
        case let .rotation(_, activationRadians):
            if !activationRadians.isFinite || !(0.05...Double.pi).contains(activationRadians) {
                issues.append(.invalidPrimitiveParameters(index: index))
            }
        case .zone:
            break
        case let .contactSequence(releaseOrder):
            let expectedFingerCount = Set(releaseOrder).count
            if !(2...GestureFrame.maximumContactCount).contains(expectedFingerCount)
                || releaseOrder.count != expectedFingerCount
                || Set(releaseOrder) != Set(1...expectedFingerCount)
            {
                issues.append(.invalidPrimitiveParameters(index: index))
            }
        case let .shape(template):
            if template.points.count < GestureShapeTemplate.minimumPointCount
                || template.points.count > GestureShapeTemplate.maximumPointCount
                || !template.tolerance.isFinite
                || !(0...GestureShapeTemplate.maximumTolerance).contains(template.tolerance)
            {
                issues.append(.invalidPrimitiveParameters(index: index))
            }
        case let .unsupported(kind):
            issues.append(.unsupportedPrimitive(index: index, kind: kind))
        }
    }

    private static func isUnitValue(_ value: Double) -> Bool {
        value.isFinite && value > 0 && value <= 1
    }

    private static func supportsActivation(_ definition: CustomGestureDefinition) -> Bool {
        switch definition.activation {
        case .discrete:
            return definition.stages.count == 1
        case .staged:
            return (2...CustomGestureDefinition.maximumStageCount).contains(
                definition.stages.count
            )
        case .continuousOneAxis:
            guard definition.stages.count == 1,
                case let .translation(direction, _, _) = definition.stages[0].primitive
            else { return false }
            return direction != .any
        case .continuousTwoAxis:
            guard definition.stages.count == 1,
                case let .translation(direction, _, _) = definition.stages[0].primitive
            else { return false }
            return direction == .any
        }
    }
}

public extension CustomGesturePrimitive {
    /// Whether this primitive can occupy a stage in a compound gesture without
    /// creating an impossible contact lifecycle.
    func supportsCompoundStage(at index: Int, isFinal: Bool) -> Bool {
        guard index >= 0 else { return false }
        if !isFinal, requiresReleaseToCommit { return false }
        if index > 0, isMovementSensitiveStationaryPrimitive { return false }
        if case .unsupported = self { return false }
        return true
    }

    var requiresReleaseToCommit: Bool {
        switch self {
        case .tap, .physicalClick, .contactSequence, .shape:
            true
        case let .zone(end):
            end != nil
        case .hold, .translation, .scale, .rotation, .unsupported:
            false
        }
    }

    var isMovementSensitiveStationaryPrimitive: Bool {
        switch self {
        case .tap, .physicalClick, .hold: true
        case .translation, .scale, .rotation, .zone, .contactSequence, .shape, .unsupported: false
        }
    }
}
