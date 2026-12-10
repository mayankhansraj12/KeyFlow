import KeyFlowCore
import SwiftUI

/// Gestures: the fixed trackpad features, each with its gesture and switch,
/// plus links to related pages.
struct GestureSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.keyFlowNavigate) private var navigate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        SettingsPage(
            "Gestures",
            intro: "Turn on the trackpad gestures you want. Each tap or click can belong to one feature."
        ) {
            VolumeGestureSection(openSoundBar: { open(.soundBar, fallbackWindow: "sound-bar-settings") })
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
            SettingsRow("Calibration", systemImage: MainSection.calibration.systemImage) {
                GestureCalibrationStatusView()
            }
            SettingsNavigationRow(
                title: "Custom Gestures",
                systemImage: MainSection.customGestures.systemImage,
                value: custom.isEmpty ? "None" : "\(custom.count)"
            ) { open(.customGestures, fallbackWindow: KeyFlowWindowID.gestureStudio) }
        }
    }

    /// Opens a page, or its separate window while the page does not exist yet.
    private func open(_ section: MainSection, fallbackWindow: String) {
        if MainWindowView.availableSections.contains(section) {
            navigate(section)
        } else {
            openWindow(id: fallbackWindow)
        }
    }
}
