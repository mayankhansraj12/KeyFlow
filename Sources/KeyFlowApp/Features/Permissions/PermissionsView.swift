import SwiftUI

/// Permissions: what KeyFlow needs from macOS, why, and how to grant it.
struct PermissionsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsPage(
            "Permissions",
            intro: "macOS asks before any app can respond to your keyboard or see your screen. KeyFlow processes "
                + "input and window previews on this Mac and never sends them anywhere."
        ) {
            SettingsSection {
                ForEach(PermissionPresentation.items(for: model.permissionStatus)) { item in
                    PermissionRow(item: item) { request(item.kind) }
                }
            }
            PermissionTroubleshootingSection()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Refresh Status") { model.refreshPermissions() }
            }
        }
    }

    private func request(_ kind: PermissionItem.Kind) {
        switch kind {
        case .accessibility: model.requestAccessibilityPermission()
        case .screenRecording: model.requestScreenRecordingPermission()
        case .inputMonitoring: model.requestInputMonitoringPermission()
        }
    }
}
