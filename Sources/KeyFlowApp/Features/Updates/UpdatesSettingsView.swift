import KeyFlowCore
import SwiftUI

/// The Updates tab: current version and status, the automatic-update mode,
/// and what an update check sends.
struct UpdatesSettingsView: View {
    @EnvironmentObject private var updates: SoftwareUpdateController

    private var presentation: SoftwareUpdatePresentation {
        SoftwareUpdatePresentation(state: updates.state, installedVersion: updates.configuration.version)
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Installed version") {
                    Text("KeyFlow \(updates.configuration.version) (\(updates.configuration.build))")
                        .textSelection(.enabled)
                }
                LabeledContent("Status") {
                    Label(presentation.title, systemImage: presentation.systemImage)
                }
                Text(presentation.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if case let .downloading(_, fraction) = updates.state {
                    ProgressView(value: fraction)
                }
                LabeledContent("Last checked") {
                    Text(SoftwareUpdatePresentation.lastCheckedDescription(updates.lastSuccessfulCheck))
                }
                HStack {
                    Button("Check for Updates") { updates.checkForUpdates() }
                        .disabled(!updates.isAvailable || updates.state.isBusy)
                    primaryAction
                }
            } header: {
                Text("Software update")
            }

            Section {
                Picker("When a new version is released", selection: modeBinding) {
                    ForEach(UpdateMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
                .disabled(!updates.isAvailable)
                Text(updates.mode.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let skipped = updates.skippedBuild {
                    HStack {
                        Text("You skipped build \(skipped). Scheduled checks will not offer it again.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Offer It Again") { updates.clearSkippedVersion() }
                    }
                }
            } header: {
                Text("Automatic updates")
            } footer: {
                Text(
                    "An update check downloads a small signed file from github.com. KeyFlow sends no account, usage, or device information; GitHub receives your IP address and KeyFlow's version with the request. Before anything is installed, KeyFlow verifies the release signature, the download's SHA-256 checksum, and that the new app is signed by the same developer as this one. Your settings and macOS permissions are kept, and the replaced version is saved in ~/Library/Application Support/KeyFlow/Updates/Previous."
                )
            }
        }
        .formStyle(.grouped)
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
        default:
            EmptyView()
        }
    }

    private var modeBinding: Binding<UpdateMode> {
        Binding(get: { updates.mode }, set: { updates.setMode($0) })
    }
}
