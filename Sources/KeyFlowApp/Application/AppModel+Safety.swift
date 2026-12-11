import Foundation
import KeyFlowCore

/// Emergency pause: five plain Escapes within two seconds pause every shortcut
/// and gesture, wherever the keyboard focus is.
extension AppModel {
    static let emergencyPauseActivityTitle = "Paused after Escape was pressed five times"

    func setEmergencyPauseEnabled(_ enabled: Bool) {
        guard applicationPreferences.emergencyPauseEnabled != enabled else { return }
        applicationPreferences.emergencyPauseEnabled = enabled
        commitChanges()
    }

    /// Connects the keyboard engine's Escape counter to pausing.
    func installEmergencyPause() {
        runtime.setEmergencyPauseHandler { [weak self] in self?.handleEmergencyPause() }
    }

    func handleEmergencyPause() {
        guard applicationPreferences.emergencyPauseEnabled, !isPaused else { return }
        setPaused(true)
        runtime.resetTransientInput()
        KeyFlowLog.input.notice("Emergency pause after five Escape presses")
        appendActivity(
            ActivityRecord(
                timestamp: .now,
                mappingName: Self.emergencyPauseActivityTitle,
                trigger: "Esc ×5",
                action: "Pause KeyFlow",
                outcome: .succeeded
            )
        )
    }
}
