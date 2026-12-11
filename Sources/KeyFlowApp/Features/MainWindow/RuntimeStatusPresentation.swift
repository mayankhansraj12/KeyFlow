import Foundation

/// The single answer to "is KeyFlow working?", shown in the Overview hero, the
/// sidebar footer, and the menu-bar menu. States are checked in priority order.
struct RuntimeStatusPresentation: Equatable {
    enum Kind: Equatable {
        case loading
        case readOnly
        case paused
        case recordingShortcut
        case permissionRequired(String)
        case keyboardFailed(String)
        case starting
        case activeWithoutTrackpad(String)
        case active
    }

    struct Inputs: Equatable {
        var configurationStatus: ConfigurationStatus
        var isPaused: Bool
        var isRecording: Bool
        var engineStatus: KeyboardEngineStatus
        var multitouchStatus: MultitouchProviderStatus
    }

    let kind: Kind

    init(_ inputs: Inputs) {
        kind = Self.kind(for: inputs)
    }

    private static func kind(for inputs: Inputs) -> Kind {
        if inputs.configurationStatus == .loading { return .loading }
        if case .readOnly = inputs.configurationStatus { return .readOnly }
        if inputs.isPaused { return .paused }
        if inputs.isRecording { return .recordingShortcut }
        switch inputs.engineStatus {
        case let .permissionRequired(permission): return .permissionRequired(permission)
        case let .failed(message): return .keyboardFailed(message)
        case .starting, .stopped: return .starting
        case .running: break
        }
        switch inputs.multitouchStatus {
        case let .unavailable(issue), let .failed(issue):
            return .activeWithoutTrackpad(issue.userFacingDescription)
        case .starting, .running:
            return .active
        }
    }

    /// One word for the sidebar footer.
    var shortTitle: String {
        switch kind {
        case .loading, .starting: "Starting…"
        case .readOnly, .permissionRequired, .keyboardFailed: "Needs Attention"
        case .paused: "Paused"
        case .recordingShortcut: "Recording"
        case .activeWithoutTrackpad, .active: "Active"
        }
    }

    /// The Overview hero and menu status line.
    var title: String {
        switch kind {
        case .loading: "KeyFlow is starting"
        case .readOnly: "Settings need attention"
        case .paused: "KeyFlow is paused"
        case .recordingShortcut: "Recording a shortcut"
        case .permissionRequired: "KeyFlow needs permission"
        case .keyboardFailed: "Shortcuts are unavailable"
        case .starting: "KeyFlow is starting"
        case .activeWithoutTrackpad, .active: "KeyFlow is active"
        }
    }

    var detail: String {
        switch kind {
        case .loading, .starting: "Loading your shortcuts and gestures."
        case .readOnly: "Changes are not being saved. Open KeyFlow to resolve the problem."
        case .paused: "Shortcuts and gestures won't run until you resume."
        case .recordingShortcut: "Shortcuts and gestures pause while you record."
        case let .permissionRequired(permission): "Grant \(permission) access in Permissions."
        case let .keyboardFailed(message): message
        case let .activeWithoutTrackpad(reason): "Shortcuts are running. Trackpad gestures are unavailable: \(reason)"
        case .active: "Shortcuts and trackpad gestures are running."
        }
    }

    /// The disabled status line at the top of the menu-bar menu.
    var menuTitle: String {
        switch kind {
        case .active, .activeWithoutTrackpad: "KeyFlow Is Active"
        case .paused: "KeyFlow Is Paused"
        case .recordingShortcut: "Paused While Recording a Shortcut"
        case .loading, .starting: "Starting…"
        case let .permissionRequired(permission): "Needs \(permission) Permission"
        case .keyboardFailed: "Shortcuts Unavailable"
        case .readOnly: "Settings Can't Be Saved"
        }
    }

    /// The menu-bar icon while KeyFlow is paused or recording, replacing the
    /// chosen icon so the state is visible without opening the menu.
    static let pausedMenuBarSymbol = "pause.circle"

    var tone: KFStatusTone {
        switch kind {
        case .loading, .starting, .recordingShortcut: .info
        case .readOnly, .keyboardFailed: .critical
        case .permissionRequired, .activeWithoutTrackpad: .caution
        case .paused: .neutral
        case .active: .positive
        }
    }

    /// Whether Pause / Resume applies in this state.
    var canTogglePause: Bool {
        switch kind {
        case .loading, .readOnly, .recordingShortcut: false
        default: true
        }
    }
}
