import Foundation

public enum CustomGestureActionCompatibilityIssue: Equatable, Sendable {
    case unsupportedAction(ActionKind)
    case incompatibleActivation(action: ActionKind, activation: CustomGestureActivation)
    case missingApplication
    case invalidArgument(MappingValidationError)
}

public enum CustomGestureActionCatalog {
    public static let discreteActions: [ActionKind] = ActionCatalog.actions(for: .discreteGesture)

    public static func compatibleActions(
        for activation: CustomGestureActivation
    ) -> [ActionKind] {
        switch activation {
        case .discrete, .staged:
            discreteActions
        case .continuousOneAxis:
            ActionCatalog.actions(for: .continuousGesture)
        case .continuousTwoAxis:
            ActionCatalog.actions(for: .windowSwitcherGesture)
        }
    }

    public static func validate(
        _ action: ActionDefinition,
        activation: CustomGestureActivation
    ) -> CustomGestureActionCompatibilityIssue? {
        guard ![ActionKind.openURL, .typeText].contains(action.kind) else {
            return .unsupportedAction(action.kind)
        }
        guard compatibleActions(for: activation).contains(action.kind) else {
            return .incompatibleActivation(action: action.kind, activation: activation)
        }
        switch ActionArgumentValidator.issue(for: action) {
        case nil: return nil
        case .missingApplication?: return .missingApplication
        case let issue?: return .invalidArgument(issue)
        }
    }
}

extension CustomGestureActivation {
    /// The action-library family a gesture with this activation belongs to.
    public var actionFamily: ActionTriggerFamily {
        switch self {
        case .discrete, .staged: .discreteGesture
        case .continuousOneAxis: .continuousGesture
        case .continuousTwoAxis: .windowSwitcherGesture
        }
    }
}
