import KeyFlowCore
import SwiftUI

extension EnvironmentValues {
    /// The app's Secure Input monitor. Absent in previews and render tests,
    /// where the Secure Input views draw nothing.
    @Entry var secureInputMonitor: SecureInputMonitor?
    /// The launch health recorder, absent in previews and render tests.
    @Entry var launchHealth: LaunchHealthRecorder?
    /// The frontmost-application monitor, absent in previews and render tests.
    @Entry var frontmostApplication: FrontmostApplicationMonitor?
    /// Sequences a Run Sequence action can choose, injected by each window.
    @Entry var availableSequences: [ActionSequence] = []
    /// The Caps Lock mapping, absent in previews and render tests.
    @Entry var hyperKeyRemapper: HyperKeyRemapper?
}

/// The Overview notice after KeyFlow started paused for safety.
struct SafeStartBanner: View {
    @ObservedObject var recorder: LaunchHealthRecorder
    let onResume: () -> Void

    var body: some View {
        if recorder.startedPausedForSafety {
            InlineBanner(
                tone: .caution,
                title: "KeyFlow started paused",
                message: "The last two launches didn't finish starting, so shortcuts and gestures are paused "
                    + "until you resume. If KeyFlow misbehaves again, check Permissions and your configuration backups."
            ) {
                Button("Resume") {
                    recorder.dismissSafetyNotice()
                    onResume()
                }
            }
        }
    }
}

/// The Overview notice shown while Secure Input hides key presses.
struct SecureInputBanner: View {
    @ObservedObject var monitor: SecureInputMonitor

    var body: some View {
        if monitor.isSecureInputOn {
            InlineBanner(
                tone: .caution,
                title: "Keyboard shortcuts unavailable",
                message: "Another app turned on Secure Input, for example a password field or Terminal's "
                    + "Secure Keyboard Entry, so macOS hides key presses. Shortcuts work again when it turns off."
            )
        }
    }
}

/// The General page's Secure Input row.
struct SecureInputStatusRow: View {
    @ObservedObject var monitor: SecureInputMonitor

    var body: some View {
        SettingsRow(
            "Secure Input",
            detail: monitor.isSecureInputOn
                ? "On in another app. Keyboard shortcuts can't see key presses until it turns off."
                : "Off. KeyFlow checks once a second and learns only whether it is on."
        ) {
            StatusLabel(monitor.isSecureInputOn ? "On" : "Off", tone: monitor.isSecureInputOn ? .caution : .positive)
        }
    }
}
