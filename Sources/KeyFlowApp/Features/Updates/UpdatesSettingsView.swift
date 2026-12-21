import KeyFlowCore
import SwiftUI

/// Updates: the installed version, update status, and how much KeyFlow does on
/// its own when a new version is released.
struct UpdatesSettingsView: View {
    @EnvironmentObject private var updates: SoftwareUpdateController

    private var presentation: SoftwareUpdatePresentation {
        SoftwareUpdatePresentation(state: updates.state, installedVersion: updates.configuration.version)
    }

    var body: some View {
        SettingsPage("Updates") {
            SettingsSection("Software Update") {
                SettingsValueRow(
                    title: "Installed version",
                    value: "KeyFlow \(updates.configuration.version) (\(updates.configuration.build))",
                    selectable: true
                )
                SettingsRow(presentation.title, detail: presentation.message, systemImage: presentation.systemImage) {
                    primaryAction
                }
                if case let .downloading(_, fraction) = updates.state {
                    ProgressView(value: fraction)
                        .padding(.horizontal, KFLayout.rowPaddingH)
                        .padding(.vertical, KFSpacing.s)
                }
                SettingsRow(
                    "Last checked",
                    detail: SoftwareUpdatePresentation.lastCheckedDescription(updates.lastSuccessfulCheck)
                ) {
                    Button("Check Now") { updates.checkForUpdates() }
                        .disabled(!updates.isAvailable || updates.state.isBusy)
                }
            }
            SettingsSection(
                "Automatic Updates",
                footer: "An update check downloads a small signed file from github.com. KeyFlow sends no account, "
                    + "usage, or device information; GitHub receives your IP address and KeyFlow's version. Before "
                    + "installing, KeyFlow verifies the release signature, the download's checksum, and that the new "
                    + "app is signed by the same developer. Your settings and macOS permissions are kept, and the "
                    + "replaced version is saved in ~/Library/Application Support/KeyFlow/Updates/Previous."
            ) {
                SettingsPickerRow(
                    title: "When a new version is released", detail: updates.mode.detail, selection: modeBinding
                ) {
                    ForEach(UpdateMode.allCases) { Text($0.displayName).tag($0) }
                }
                .disabled(!updates.isAvailable)
                SettingsPickerRow(
                    title: "Update channel", detail: updates.channel.detail,
                    selection: Binding(get: { updates.channel }, set: { updates.setChannel($0) })
                ) {
                    ForEach(UpdateChannel.allCases) { Text($0.displayName).tag($0) }
                }
                .disabled(!updates.isAvailable)
                if updates.channel == .beta {
                    SettingsRow(
                        "Leaving beta",
                        detail: "Switching back to Stable keeps this build until a newer stable release arrives. "
                            + "KeyFlow never installs an older version."
                    )
                }
                if let skipped = updates.skippedBuild {
                    SettingsRow("Skipped build \(skipped)", detail: "Scheduled checks will not offer it again.") {
                        Button("Offer It Again") { updates.clearSkippedVersion() }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var primaryAction: some View {
        switch updates.state {
        case .available, .readyToInstall:
            Button("Install and Relaunch") { updates.installUpdate() }
                .buttonStyle(.borderedProminent)
        case .installed:
            Button("Relaunch Now") { updates.relaunchNow() }
                .buttonStyle(.borderedProminent)
        case .checking, .installing:
            ProgressView().controlSize(.small)
        default:
            EmptyView()
        }
    }

    private var modeBinding: Binding<UpdateMode> {
        Binding(get: { updates.mode }, set: { updates.setMode($0) })
    }
}
