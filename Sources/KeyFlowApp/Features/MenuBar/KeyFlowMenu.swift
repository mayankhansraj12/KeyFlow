import AppKit
import SwiftUI

/// The menu-bar menu: KeyFlow's status, pausing, quick links to pages and
/// Gesture Studio, updates, and help.
struct KeyFlowMenu: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var model: AppModel
    @ObservedObject var updates: SoftwareUpdateController
    let navigator: MainWindowNavigator
    let whatsNew: WhatsNewController?

    var body: some View {
        let status = model.runtimeStatus
        Text(statusLine(status))
        if case .permissionRequired = status.kind {
            Button("Grant Accessibility Access…") { open(.permissions) }
        }
        Divider()
        if status.canTogglePause {
            Button(model.isPaused ? "Resume KeyFlow" : "Pause KeyFlow") { model.setPaused(!model.isPaused) }
        }
        if model.isRecording {
            Button("Stop Recording Shortcut") { model.setRecording(false) }
        }
        if let keepAwake = model.keepAwakeController {
            KeepAwakeMenuItem(controller: keepAwake)
        }
        Divider()
        Button("Open KeyFlow") { open(.overview) }
        Button("Shortcuts") { open(.shortcuts) }
        Button("Gestures") { open(.gestures) }
        Button("Gesture Studio") { openWindow(id: KeyFlowWindowID.gestureStudio) }
        Divider()
        if let title = SoftwareUpdatePresentation.menuItemTitle(for: updates.state) {
            Button(title) {
                if case .installed = updates.state {
                    updates.relaunchNow()
                } else {
                    updates.presenter?.present(activating: true)
                }
            }
        }
        if let whatsNew {
            WhatsNewMenuItem(controller: whatsNew)
        }
        Button("Check for Updates…") { updates.checkForUpdates() }
            .disabled(!updates.isAvailable)
        Divider()
        if let supportURL = KeyFlowExternalLinks.supportURL {
            Link("Support…", destination: supportURL)
        }
        if let privacyURL = KeyFlowExternalLinks.privacyPolicyURL {
            Link("Privacy Policy…", destination: privacyURL)
        }
        Button("About KeyFlow") { open(.about) }
        Divider()
        Button("Quit KeyFlow") { NSApp.terminate(nil) }
    }

    private func statusLine(_ status: RuntimeStatusPresentation) -> String {
        if status.kind == .active, model.configurationNotice != nil { return "KeyFlow Has a Notice" }
        return status.menuTitle
    }

    private func open(_ section: MainSection) {
        navigator.show(section)
        MainWindowOpener.open(using: openWindow)
    }
}
