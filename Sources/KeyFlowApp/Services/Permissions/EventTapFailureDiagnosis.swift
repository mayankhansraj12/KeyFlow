import Foundation

/// Explains why macOS refused KeyFlow's keyboard event tap.
///
/// KeyFlow installs an active (`.defaultTap`) tap, which macOS authorises through
/// Accessibility and event posting (both listed in the Accessibility pane).
/// Input Monitoring governs listen-only taps, so it is named only when every
/// Accessibility check passes and it is the one grant still missing; KeyFlow keeps
/// requesting it because some macOS releases may still consult it.
enum EventTapFailureDiagnosis {
    static func status(
        accessibilityTrusted: Bool,
        postEventGranted: Bool,
        listenEventGranted: Bool
    ) -> KeyboardEngineStatus {
        if !accessibilityTrusted || !postEventGranted {
            return .permissionRequired("Accessibility")
        }
        if !listenEventGranted {
            return .permissionRequired("Input Monitoring")
        }
        return .failed("macOS rejected the keyboard event tap even though permission preflight passed.")
    }
}
