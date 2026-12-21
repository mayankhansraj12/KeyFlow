import KeyFlowCore
import SwiftUI

/// Hyper Key: Caps Lock becomes ✦, a modifier no app uses.
struct HyperKeyView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.hyperKeyRemapper) private var remapper

    var body: some View {
        SettingsPage("Hyper Key") {
            InlineBanner(
                tone: .info,
                title: "Beta",
                message: "Hyper Key changes how Caps Lock reaches every app. Turning it off, pausing KeyFlow, or "
                    + "quitting gives Caps Lock back at once."
            )
            SettingsSection(
                "Caps Lock as ✦",
                footer: "Hold Caps Lock and press a key to run a ✦ shortcut. Record ✦ shortcuts on the Shortcuts "
                    + "page by holding Caps Lock while recording. Keys pressed with ✦ never type into apps."
            ) {
                SettingsToggleRow(
                    title: "Use Caps Lock as Hyper",
                    detail: "Caps Lock stops switching letter case while this is on.",
                    isOn: binding(\.isEnabled)
                )
                SettingsToggleRow(
                    title: "Tap Caps Lock for Escape",
                    detail: "A quick tap on its own sends Escape.",
                    isOn: binding(\.tapSendsEscape)
                )
                .disabled(!model.hyperKey.isEnabled)
                if let remapper {
                    HyperKeyStatusRow(remapper: remapper)
                }
            }
            .disabled(!model.isConfigurationEditable)
            SettingsSection("If Caps Lock Stops Working") {
                SettingsRow(
                    "Relaunch KeyFlow, or log out",
                    detail: "KeyFlow removes its mapping whenever it quits normally. After a crash, relaunching "
                        + "or logging out restores Caps Lock."
                )
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<HyperKeySettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.hyperKey[keyPath: keyPath] },
            set: { value in
                var settings = model.hyperKey
                settings[keyPath: keyPath] = value
                model.setHyperKey(settings)
            }
        )
    }
}

struct HyperKeyStatusRow: View {
    @ObservedObject var remapper: HyperKeyRemapper

    var body: some View {
        let presentation = HyperKeyPresentation.status(remapper.status)
        SettingsRow("Status", detail: presentation.detail) {
            StatusLabel(presentation.title, tone: presentation.tone)
        }
    }
}

enum HyperKeyPresentation {
    static func status(_ status: HyperKeyRemapper.Status) -> (title: String, detail: String, tone: KFStatusTone) {
        switch status {
        case .off: ("Off", "Caps Lock works normally.", .neutral)
        case .active: ("On", "Caps Lock is ✦ while KeyFlow is running.", .positive)
        case .conflict:
            (
                "Can't Turn On",
                "Another app or Keyboard settings already remaps Caps Lock. Remove that remap, then turn this on again.",
                .caution
            )
        case .failed:
            ("Didn't Work", "macOS refused the Caps Lock mapping. Try again after relaunching KeyFlow.", .caution)
        }
    }
}
