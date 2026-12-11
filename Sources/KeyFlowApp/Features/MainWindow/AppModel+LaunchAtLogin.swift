import Foundation

extension AppModel {
    /// True while launch at login is requested, including while macOS awaits approval.
    var launchAtLoginEnabled: Bool { launchAtLoginStatus.isRequested }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItemService.setEnabled(enabled)
            refreshLaunchAtLoginStatus()
        } catch {
            refreshLaunchAtLoginStatus()
            // macOS reports a login item the user switched off as a registration
            // error; the settings row explains how to approve it instead.
            guard !enabled || launchAtLoginStatus != .requiresApproval else { return }
            errorMessage = "Could not change launch-at-login: \(error.localizedDescription)"
        }
    }

    func openLoginItemsSettings() {
        loginItemService.openLoginItemsSettings()
    }
}
