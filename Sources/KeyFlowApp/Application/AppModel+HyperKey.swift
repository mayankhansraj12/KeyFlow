import Combine
import KeyFlowCore

@MainActor
extension AppModel {
    var hyperKey: HyperKeySettings { applicationPreferences.hyperKey }

    func setHyperKey(_ settings: HyperKeySettings) {
        guard applicationPreferences.hyperKey != settings else { return }
        applicationPreferences.hyperKey = settings
        commitChanges()
    }

    /// Keeps Caps Lock mapped exactly while Hyper Key is on and KeyFlow isn't
    /// paused, so pausing or the emergency pause always gives Caps Lock back.
    func installHyperKey(_ remapper: HyperKeyRemapper) {
        remapper.reconcile(enabled: hyperKey.isEnabled)
        remapper.observation = Publishers.CombineLatest(
            $isPaused, $applicationPreferences.map(\.hyperKey.isEnabled)
        )
        .map { paused, enabled in enabled && !paused }
        .removeDuplicates()
        .sink { [weak remapper] active in remapper?.setActive(active) }
    }
}
