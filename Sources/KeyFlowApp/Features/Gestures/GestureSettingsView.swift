import KeyFlowCore
import SwiftUI

/// Gestures: the fixed trackpad features, each with its gesture and switch,
/// plus links to related pages.
struct GestureSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.keyFlowNavigate) private var navigate

    var body: some View {
        SettingsPage(
            "Gestures",
            intro: "Turn on the trackpad gestures you want. Each tap or click can belong to one feature."
        ) {
            VolumeGestureSection(openSoundBar: { navigate(.soundBar) })
            SettingsSection("Media") {
                DiscreteGestureRow(feature: .mute)
                DiscreteGestureRow(feature: .playPause)
            }
            ScreenshotSavingSection()
            related
        }
        .onAppear { model.refreshSystemScreenshotDestination() }
    }

    private var related: some View {
        let custom = model.gestureSettings.customGestures
        return SettingsSection("Related") {
            SettingsNavigationRow(
                title: "Window Switcher",
                systemImage: MainSection.windowSwitcher.systemImage,
                value: model.gestureSettings.interactiveWindowSwitcherEnabled ? "On" : "Off"
            ) { navigate(.windowSwitcher) }
            SettingsNavigationRow(
                title: "Calibration",
                systemImage: MainSection.calibration.systemImage,
                value: GestureCalibrationStatus(
                    profile: model.gestureSettings.calibrationProfile,
                    systemVersion: .current
                ).canReset ? "Calibrated" : "KeyFlow defaults"
            ) { navigate(.calibration) }
            SettingsNavigationRow(
                title: "Custom Gestures",
                systemImage: MainSection.customGestures.systemImage,
                value: custom.isEmpty ? "None" : "\(custom.count)"
            ) { navigate(.customGestures) }
        }
    }
}
