import AppKit
import SwiftUI

@main
struct KeyFlowApp: App {
    @NSApplicationDelegateAdaptor(KeyFlowApplicationDelegate.self) private var applicationDelegate
    @StateObject private var gestureCalibrationLaunch = GestureCalibrationLaunchContext()

    var body: some Scene {
        Window("KeyFlow", id: "main") {
            ContentView()
                .environmentObject(applicationDelegate.model)
                .environmentObject(applicationDelegate.softwareUpdate)
                .keyFlowWindow(.main, alerts: applicationDelegate.windowAlerts)
        }
        .defaultSize(width: 1040, height: 680)
        .commands {
            CommandGroup(after: .newItem) {
                Button("New Shortcut") { applicationDelegate.model.addKeyboardMapping() }
                    .keyboardShortcut("n", modifiers: [.command])
            }
        }

        Window("Sound Bar", id: "sound-bar-settings") {
            SoundBarSettingsView()
                .environmentObject(applicationDelegate.model)
                .keyFlowWindow(.auxiliary, alerts: applicationDelegate.windowAlerts)
        }
        .defaultSize(width: 700, height: 520)
        .windowResizability(.contentSize)

        Window("Gesture Calibration", id: "gesture-calibration") {
            GestureCalibrationWindow(
                appModel: applicationDelegate.model,
                mode: gestureCalibrationLaunch.requestedMode
            )
            .id(gestureCalibrationLaunch.requestID)
            .keyFlowWindow(.auxiliary, alerts: applicationDelegate.windowAlerts)
        }
        .defaultSize(width: 760, height: 600)

        Window("Gesture Studio", id: "gesture-studio") {
            GestureStudioWindow(appModel: applicationDelegate.model)
                .environmentObject(applicationDelegate.model)
                .environmentObject(gestureCalibrationLaunch)
                .keyFlowWindow(.auxiliary, alerts: applicationDelegate.windowAlerts)
        }
        .defaultSize(width: 920, height: 640)

        MenuBarExtra {
            KeyFlowMenu(model: applicationDelegate.model, updates: applicationDelegate.softwareUpdate)
        } label: {
            KeyFlowMenuBarLabel(model: applicationDelegate.model)
        }
    }
}

private struct KeyFlowMenuBarLabel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Image(systemName: model.applicationPreferences.menuBarIconStyle.systemSymbolName)
            .symbolRenderingMode(.monochrome)
            .accessibilityLabel(model.isPaused || model.isRecording ? "KeyFlow — Paused" : "KeyFlow")
    }
}

private struct KeyFlowMenu: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var model: AppModel
    @ObservedObject var updates: SoftwareUpdateController

    var body: some View {
        Button("Open KeyFlow") { showMainWindow() }
        if let title = SoftwareUpdatePresentation.menuItemTitle(for: updates.state) {
            Button(title) {
                if case .installed = updates.state {
                    updates.relaunchNow()
                } else {
                    updates.presenter?.present(activating: true)
                }
            }
        }
        Divider()
        Toggle(
            "Pause All Mappings",
            isOn: Binding(get: { model.isPaused }, set: { model.setPaused($0) })
        )
        Text(engineStatusSummary)
        if model.isRecording {
            Text("Mappings paused while recording a shortcut")
            Button("Stop Recording Shortcut") { model.setRecording(false) }
        }
        if case .readOnly = model.configurationStatus {
            Text("Configuration needs attention — changes are not saved")
        } else if model.configurationNotice != nil {
            Text("Configuration notice — open KeyFlow for details")
        }
        Divider()
        Button("Check for Updates…") { updates.checkForUpdates() }
            .disabled(!updates.isAvailable)
        if let supportURL = KeyFlowExternalLinks.supportURL {
            Link("Support…", destination: supportURL)
        }
        if let privacyURL = KeyFlowExternalLinks.privacyPolicyURL {
            Link("Privacy Policy…", destination: privacyURL)
        }
        Divider()
        Button("Quit KeyFlow") { NSApp.terminate(nil) }
    }

    private func showMainWindow() {
        // Unlike searching NSApp.windows, this recreates the singleton scene
        // after its last window has been closed.
        openWindow(id: "main")
        DispatchQueue.main.async {
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private var engineStatusSummary: String {
        switch model.engineStatus {
        case .running: "Keyboard engine running"
        case .starting: "Keyboard engine starting…"
        case let .permissionRequired(permission): "Permission required: \(permission)"
        case .stopped: "Keyboard engine stopped"
        case .failed: "Keyboard engine failed"
        }
    }
}

enum KeyFlowExternalLinks {
    static var supportURL: URL? { bundleURL(forKey: "KeyFlowSupportURL") }
    static var privacyPolicyURL: URL? { bundleURL(forKey: "KeyFlowPrivacyPolicyURL") }

    private static func bundleURL(forKey key: String) -> URL? {
        guard
            let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
            let url = URL(string: value),
            url.scheme == "https"
        else { return nil }
        return url
    }
}
