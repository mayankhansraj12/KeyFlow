import Foundation

/// A notice at the top of a page when something that page depends on is
/// missing, such as a permission or the trackpad.
struct FeatureRequirement: Equatable {
    enum Action: Equatable {
        case openPermissions
        case grantScreenRecording
    }

    let tone: KFStatusTone
    let title: String
    let message: String
    let action: Action?

    var actionTitle: String? {
        switch action {
        case .openPermissions: "Open Permissions"
        case .grantScreenRecording: "Grant Access…"
        case nil: nil
        }
    }
}

enum FeatureRequirementPresentation {
    static func requirement(
        for section: MainSection,
        engineStatus: KeyboardEngineStatus,
        multitouchStatus: MultitouchProviderStatus,
        screenRecordingGranted: Bool
    ) -> FeatureRequirement? {
        switch section {
        case .shortcuts:
            return keyboardRequirement(engineStatus)
        case .gestures, .soundBar, .customGestures, .calibration:
            return trackpadRequirement(multitouchStatus)
        case .windowSwitcher:
            if let trackpad = trackpadRequirement(multitouchStatus) { return trackpad }
            guard !screenRecordingGranted else { return nil }
            return FeatureRequirement(
                tone: .info,
                title: "Window Previews Are Off",
                message: "The switcher shows app icons and titles. Grant Screen Recording to see live previews.",
                action: .grantScreenRecording
            )
        default:
            return nil
        }
    }

    private static func keyboardRequirement(_ status: KeyboardEngineStatus) -> FeatureRequirement? {
        switch status {
        case .permissionRequired("Input Monitoring"):
            FeatureRequirement(
                tone: .caution,
                title: "macOS Is Blocking Shortcuts",
                message: "Grant Input Monitoring so KeyFlow can see your shortcuts.",
                action: .openPermissions
            )
        case .permissionRequired:
            FeatureRequirement(
                tone: .caution,
                title: "Shortcuts Are Off",
                message: "KeyFlow needs Accessibility access to respond to keyboard shortcuts.",
                action: .openPermissions
            )
        case let .failed(message):
            FeatureRequirement(tone: .critical, title: "Shortcuts Are Unavailable", message: message, action: nil)
        case .running, .starting, .stopped:
            nil
        }
    }

    private static func trackpadRequirement(_ status: MultitouchProviderStatus) -> FeatureRequirement? {
        switch status {
        case let .unavailable(issue), let .failed(issue):
            FeatureRequirement(
                tone: .caution,
                title: "Trackpad Gestures Are Unavailable",
                message: "\(issue.userFacingDescription). Keyboard shortcuts keep working.",
                action: nil
            )
        case .starting, .running:
            nil
        }
    }
}
