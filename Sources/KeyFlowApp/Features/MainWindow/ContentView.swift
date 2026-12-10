import AppKit
import KeyFlowCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ConfigurationStatusBanner()
            TabView {
                // Settings are not editable until the configuration has loaded,
                // or while it is read-only, so no edit is silently discarded.
                MappingsView()
                    .disabled(!model.isConfigurationEditable)
                    .tabItem { Label("Shortcuts", systemImage: "keyboard") }
                GestureSettingsView()
                    .disabled(!model.isConfigurationEditable)
                    .tabItem { Label("Gestures", systemImage: "hand.draw") }
                WindowSwitcherSettingsView()
                    .disabled(!model.isConfigurationEditable)
                    .tabItem { Label("Switcher", systemImage: "rectangle.3.group") }
                ActivityView()
                    .tabItem { Label("Activity", systemImage: "waveform.path.ecg") }
                PermissionsView()
                    .tabItem { Label("Permissions", systemImage: "lock.shield") }
                UpdatesSettingsView()
                    .tabItem { Label("Updates", systemImage: "arrow.triangle.2.circlepath") }
            }
        }
        .frame(minWidth: 860, minHeight: 560)
        .textSelection(.disabled)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
        // `errorMessage` alerts are presented app-wide by ConfigurationAlertPresenter,
        // in whichever KeyFlow window is key.
    }
}
