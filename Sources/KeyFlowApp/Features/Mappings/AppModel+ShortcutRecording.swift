import Foundation

extension AppModel {
    /// Recording pauses every mapping so the recorded keys cannot trigger actions.
    /// The pause is bounded: it ends when the app resigns active or after a timeout.
    func setRecording(_ recording: Bool) {
        isRecording = recording
        runtime.setPaused(recording || isPaused)
        if recording {
            shortcutRecordingGuard.arm { [weak self] in
                guard let self, isRecording else { return }
                KeyFlowLog.application.info("Shortcut recording ended without a shortcut")
                setRecording(false)
            }
        } else {
            shortcutRecordingGuard.disarm()
        }
    }
}
