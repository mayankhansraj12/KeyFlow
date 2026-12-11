import KeyFlowCore
import SwiftUI

/// General: startup, Dock and menu-bar presence, pausing, and engine status.
struct GeneralSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.secureInputMonitor) private var secureInput

    var body: some View {
        SettingsPage("General") {
            SettingsSection("Startup") {
                SettingsToggleRow(
                    title: "Launch KeyFlow at login",
                    detail: "Shortcuts and gestures work without opening this window.",
                    isOn: Binding(get: { model.launchAtLoginEnabled }, set: { model.setLaunchAtLogin($0) })
                )
                loginItemNote
            }
            SettingsSection("Dock and Menu Bar", footer: "Every icon adapts to light and dark menu bars.") {
                SettingsToggleRow(
                    title: "Show KeyFlow in the Dock",
                    detail: "When hidden, KeyFlow stays available from its menu-bar icon.",
                    isOn: Binding(
                        get: { !model.applicationPreferences.hideFromDock },
                        set: { model.setHiddenFromDock(!$0) }
                    )
                )
                if model.dockVisibilityRequiresRelaunch {
                    SettingsRow("Relaunch to update the Dock", systemImage: "arrow.clockwise") {
                        Button("Relaunch KeyFlow") { model.relaunchToApplyDockVisibility() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                SettingsRow("Menu bar icon") {
                    MenuBarIconPicker(
                        selection: model.applicationPreferences.menuBarIconStyle,
                        select: model.setMenuBarIconStyle
                    )
                }
            }
            .disabled(!model.isConfigurationEditable)
            SettingsSection("Safety") {
                SettingsToggleRow(
                    title: "Pause KeyFlow",
                    detail: "Stops all shortcuts and gestures until you resume, also from the menu bar. "
                        + "Input keeps working normally if KeyFlow's engine cannot run.",
                    isOn: Binding(get: { model.isPaused }, set: { model.setPaused($0) })
                )
                SettingsToggleRow(
                    title: "Emergency pause",
                    detail: "Press Escape five times within two seconds to pause all shortcuts and gestures. "
                        + "Escape still reaches your apps.",
                    isOn: Binding(
                        get: { model.applicationPreferences.emergencyPauseEnabled },
                        set: { model.setEmergencyPauseEnabled($0) }
                    )
                )
                .disabled(!model.isConfigurationEditable)
                if let secureInput {
                    SecureInputStatusRow(monitor: secureInput)
                }
            }
            SuspendedApplicationsSection()
            SettingsSection("Status") {
                SettingsRow("Keyboard shortcuts") {
                    StatusLabel(keyboardStatus.text, tone: keyboardStatus.tone)
                }
                SettingsRow("Trackpad gestures", detail: trackpadDetail) {
                    StatusLabel(trackpadStatus.text, tone: trackpadStatus.tone)
                }
            }
        }
        .onAppear { model.refreshLaunchAtLoginStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Approval happens in System Settings, so re-read it when the user returns.
            model.refreshLaunchAtLoginStatus()
        }
    }

    @ViewBuilder
    private var loginItemNote: some View {
        switch model.launchAtLoginStatus {
        case .requiresApproval:
            InlineBanner(
                tone: .caution,
                title: "macOS needs your approval",
                message: "Turn KeyFlow on in System Settings › General › Login Items."
            ) {
                Button("Open Login Items…") { model.openLoginItemsSettings() }
            }
            .padding(KFSpacing.s)
        case .unavailable:
            InlineBanner(
                tone: .caution,
                title: "macOS could not register this copy",
                message: "Move KeyFlow to the Applications folder and try again."
            )
            .padding(KFSpacing.s)
        case .enabled, .disabled:
            EmptyView()
        }
    }

    private var keyboardStatus: (text: String, tone: KFStatusTone) {
        switch model.engineStatus {
        case .running: ("Running", .positive)
        case .starting: ("Starting", .info)
        case .stopped: ("Stopped", .neutral)
        case let .permissionRequired(permission): ("Needs \(permission)", .caution)
        case .failed: ("Unavailable", .critical)
        }
    }

    private var trackpadStatus: (text: String, tone: KFStatusTone) {
        switch model.multitouchStatus {
        case .running: ("Running", .positive)
        case .starting: ("Starting", .info)
        case .unavailable, .failed: ("Unavailable", .caution)
        }
    }

    private var trackpadDetail: String {
        switch model.multitouchStatus {
        case let .unavailable(issue), let .failed(issue): issue.userFacingDescription
        case .starting, .running: "Experimental: keyboard shortcuts keep working if it stops."
        }
    }
}
