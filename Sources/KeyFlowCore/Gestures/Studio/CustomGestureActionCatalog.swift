import Foundation

public enum CustomGestureActionCompatibilityIssue: Equatable, Sendable {
    case unsupportedAction(ActionKind)
    case incompatibleActivation(action: ActionKind, activation: CustomGestureActivation)
    case missingApplication
}

public enum CustomGestureActionCatalog {
    public static let discreteActions: [ActionKind] = [
        .launchApplication,
        .volumeUp,
        .volumeDown,
        .toggleMute,
        .playPause,
        .captureScreenshot,
        .captureSelectionScreenshot,
    ]

    public static func compatibleActions(
        for activation: CustomGestureActivation
    ) -> [ActionKind] {
        switch activation {
        case .discrete, .staged:
            discreteActions
        case .continuousOneAxis:
            [.volumeUp, .volumeDown]
        case .continuousTwoAxis:
            [.windowSwitcher]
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
        if action.kind == .launchApplication,
            action.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return .missingApplication
        }
        return nil
    }
}
