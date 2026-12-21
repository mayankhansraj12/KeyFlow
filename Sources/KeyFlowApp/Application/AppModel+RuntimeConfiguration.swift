import KeyFlowCore

/// What the model last committed and what the runtime last received.
struct RuntimePublicationState {
    /// The configuration in effect; refused edits are rolled back to it.
    var committed: KeyFlowConfiguration?
    var runtimeInputs: RuntimeSnapshotInputs?
}

/// The configuration content a `RuntimeSnapshot` depends on. Presentation-only
/// settings are normalized away so appearance edits do not rebuild the
/// snapshot, recompile custom gestures, or cancel in-flight gestures.
struct RuntimeSnapshotInputs: Equatable {
    let mappings: [Mapping]
    let gestureSettings: GestureSettings
    let emergencyPauseEnabled: Bool
    let suspendedApplications: [String]
    let hyperKey: HyperKeySettings

    init(_ configuration: KeyFlowConfiguration) {
        mappings = configuration.mappings
        emergencyPauseEnabled = configuration.applicationPreferences.emergencyPauseEnabled
        suspendedApplications = configuration.applicationPreferences.suspendedApplications
        hyperKey = configuration.applicationPreferences.hyperKey
        var settings = configuration.gestureSettings
        settings.volumePreferences.hudAppearance = .default
        settings.volumePreferences.percentageAlignment = .left
        settings.screenshotStorage = .default
        gestureSettings = settings
    }
}

@MainActor
extension AppModel {
    func publishRuntimeSnapshot() {
        refreshWindowSwitcherAvailability()
        let configuration = currentConfiguration()
        runtimePublication.committed = configuration
        let inputs = RuntimeSnapshotInputs(configuration)
        guard inputs != runtimePublication.runtimeInputs else { return }
        runtimePublication.runtimeInputs = inputs
        runtime.update(snapshot: RuntimeSnapshot(configuration: configuration))
    }

    func currentConfiguration() -> KeyFlowConfiguration {
        KeyFlowConfiguration(
            revision: revision,
            mappings: mappings,
            windowSwitcherPreferences: windowSwitcherPreferences,
            gestureSettings: gestureSettings,
            applicationPreferences: applicationPreferences
        )
    }

    func refreshWindowSwitcherAvailability() {
        let hasCustomSwitcher = gestureSettings.customGestures.contains { definition in
            guard definition.isEnabled,
                definition.qualification.state == .qualified,
                definition.activation == .continuousTwoAxis,
                case let .supported(action)? = definition.action
            else { return false }
            return action.kind == .windowSwitcher
                && CustomGestureValidator.validate(definition).isEmpty
        }
        windowSwitcher.setEnabled(
            gestureSettings.interactiveWindowSwitcherEnabled || hasCustomSwitcher
        )
    }
}
