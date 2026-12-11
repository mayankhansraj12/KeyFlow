import KeyFlowCore
import SwiftUI

/// Apps where KeyFlow pauses itself, for example games or remote desktops
/// that need raw keys and gestures.
struct SuspendedApplicationsSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsSection(
            "Pause in These Apps",
            footer: "While one of these apps is in front, every shortcut and gesture is paused, as if you had paused "
                + "KeyFlow. Spotlight and other panels don't change the app in front."
        ) {
            ApplicationChipList(
                bundleIdentifiers: model.applicationPreferences.suspendedApplications,
                onAdd: { identifier in
                    var apps = model.applicationPreferences.suspendedApplications
                    guard !apps.contains(where: { $0.caseInsensitiveCompare(identifier) == .orderedSame }) else {
                        return
                    }
                    apps.append(identifier)
                    model.setSuspendedApplications(apps)
                },
                onRemove: { identifier in
                    model.setSuspendedApplications(
                        model.applicationPreferences.suspendedApplications.filter { $0 != identifier })
                }
            )
        }
        .disabled(!model.isConfigurationEditable)
    }
}

extension AppModel {
    func setSuspendedApplications(_ applications: [String]) {
        let limited = Array(applications.prefix(ApplicationContextTable.maximumSuspendedApplications))
        guard applicationPreferences.suspendedApplications != limited else { return }
        applicationPreferences.suspendedApplications = limited
        commitChanges()
    }
}
