import AppKit
import KeyFlowCore
import SwiftUI

struct PermissionsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                PermissionRow(
                    title: "Accessibility",
                    detail:
                        "Required to suppress shortcuts, post keyboard events, type text, and raise selected windows.",
                    granted: model.accessibilityGranted && model.postEventGranted,
                    requestTitle: "Request Access",
                    request: { model.requestAccessibilityPermission() }
                )
                PermissionRow(
                    title: "Screen Recording (Optional)",
                    detail:
                        "Adds live window thumbnails to the switcher. Also needed to save an additional screenshot copy when macOS sends screenshots to Clipboard, Preview, Mail or Messages. Titles, icons and normal screenshots work without it.",
                    granted: model.screenRecordingGranted,
                    requestTitle: "Enable Thumbnails",
                    request: { model.requestScreenRecordingPermission() }
                )
                PermissionRow(
                    title: "Input Monitoring",
                    detail:
                        "Keyboard shortcuts run through Accessibility. Grant this too if KeyFlow reports that macOS still blocks global input.",
                    granted: model.inputMonitoringGranted,
                    requestTitle: "Request Access",
                    request: { model.requestInputMonitoringPermission() }
                )
                Button("Refresh Permission Status", action: { model.refreshPermissions() })
                Button("Export Diagnostics…", action: { model.exportDiagnostics() })
                Text(
                    "Technical status — AX trusted: \(yesNo(model.accessibilityGranted)); event posting: \(yesNo(model.postEventGranted)); event listening: \(yesNo(model.inputMonitoringGranted)); thumbnails: \(yesNo(model.screenRecordingGranted))"
                )
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                if !model.accessibilityGranted || !model.postEventGranted {
                    Button("Reset Stale Accessibility Entry…") {
                        model.resetAccessibilityRegistration()
                    }
                    .help(
                        "Removes only KeyFlow's Accessibility and event-posting registrations (both listed under Accessibility), then opens System Settings so the current build can be added again."
                    )
                }
                if !model.inputMonitoringGranted {
                    Button("Reset Stale Input Monitoring Entry…") {
                        model.resetInputMonitoringRegistration()
                    }
                    .help(
                        "Removes only KeyFlow's Input Monitoring registration, then opens System Settings so the current build can be added again."
                    )
                }
                if !model.screenRecordingGranted {
                    Button("Reset Stale Screen Recording Entry…") {
                        model.resetScreenRecordingRegistration()
                    }
                    .help("Removes only KeyFlow's Screen Recording registration, then opens System Settings.")
                }
                if !model.accessibilityGranted || !model.postEventGranted || !model.inputMonitoringGranted
                    || !model.screenRecordingGranted
                {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(
                            "Request Access shows the macOS prompt first; if no prompt appears, click it again to open System Settings, then enable KeyFlow in the requested list. Screen Recording is optional: it adds thumbnails and additional screenshot copies for non-file destinations. Relaunch KeyFlow if macOS still shows the old state."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Button("Reveal KeyFlow.app in Finder") { model.revealApplicationInFinder() }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("System permissions")
            }

            Section {
                LabeledContent("Keyboard engine") {
                    Label(engineStatusText, systemImage: engineStatusIcon)
                        .foregroundStyle(engineStatusColor)
                }
                LabeledContent("Raw multitouch engine") {
                    Label(multitouchStatusText, systemImage: multitouchStatusIcon)
                        .foregroundStyle(multitouchStatusColor)
                }
                Toggle(
                    "Launch KeyFlow at login",
                    isOn: Binding(get: { model.launchAtLoginEnabled }, set: { model.setLaunchAtLogin($0) })
                )
                LaunchAtLoginStatusNote(status: model.launchAtLoginStatus) { model.openLoginItemsSettings() }
                Toggle(
                    "Hide KeyFlow from Dock",
                    isOn: Binding(
                        get: { model.applicationPreferences.hideFromDock },
                        set: { model.setHiddenFromDock($0) }
                    )
                )
                if model.dockVisibilityRequiresRelaunch {
                    HStack {
                        Label("Relaunch required to update Dock visibility", systemImage: "arrow.clockwise")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Relaunch KeyFlow") { model.relaunchToApplyDockVisibility() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } header: {
                Text("Runtime")
            } footer: {
                Text(
                    "Raw multitouch is experimental and fails open: keyboard shortcuts remain available if its private macOS provider is unavailable. When hidden from the Dock, KeyFlow remains available from its menu-bar item."
                )
            }

            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Menu Bar Icon")
                                .font(.headline)
                            Text("Choose the monochrome template shown in the macOS menu bar.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(model.applicationPreferences.menuBarIconStyle.displayName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    MenuBarIconPicker(
                        selection: model.applicationPreferences.menuBarIconStyle,
                        select: model.setMenuBarIconStyle
                    )
                }
                .padding(.vertical, 6)
            } header: {
                Text("Appearance")
            } footer: {
                Text(
                    "Touch uses the supplied KeyFlow touch motif. All choices are template icons, so macOS automatically keeps them legible in light and dark menu bars."
                )
            }

            Section("Safety") {
                Toggle(
                    "Pause all mappings",
                    isOn: Binding(get: { model.isPaused }, set: { model.setPaused($0) })
                )
                Text(
                    "If a mapping behaves unexpectedly, use the KeyFlow menu-bar item to pause the engine. Input fails open if the event tap cannot run."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear { model.refreshLaunchAtLoginStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Approval happens in System Settings, so re-read it when the user returns.
            model.refreshLaunchAtLoginStatus()
        }
    }

    private var engineStatusText: String {
        switch model.engineStatus {
        case .stopped: "Stopped"
        case .starting: "Starting"
        case .running: "Running — \(model.rawTouchContactCount) contacts"
        case let .permissionRequired(permission): "Permission required: \(permission)"
        case let .failed(message): "Failed: \(message)"
        }
    }

    private var engineStatusIcon: String {
        switch model.engineStatus {
        case .running: "checkmark.circle.fill"
        case .starting: "clock"
        case .stopped: "pause.circle"
        case .permissionRequired, .failed: "exclamationmark.triangle.fill"
        }
    }

    private var multitouchStatusText: String {
        switch model.multitouchStatus {
        case .starting: "Starting"
        case .running: "Running"
        case let .unavailable(issue): "Unavailable — \(issue.userFacingDescription)"
        case let .failed(issue): "Could not start — \(issue.userFacingDescription)"
        }
    }

    private var multitouchStatusIcon: String {
        switch model.multitouchStatus {
        case .running: "checkmark.circle.fill"
        case .starting: "clock"
        case .unavailable, .failed: "exclamationmark.triangle.fill"
        }
    }

    private var multitouchStatusColor: Color {
        switch model.multitouchStatus {
        case .running: .green
        case .starting: .secondary
        case .unavailable, .failed: .orange
        }
    }

    private var engineStatusColor: Color {
        switch model.engineStatus {
        case .running: .green
        case .starting, .stopped: .secondary
        case .permissionRequired, .failed: .orange
        }
    }

    private func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }
}

private struct MenuBarIconPicker: View {
    let selection: MenuBarIconStyle
    let select: (MenuBarIconStyle) -> Void

    private let columns = Array(
        repeating: GridItem(.flexible(minimum: 74), spacing: 10),
        count: MenuBarIconStyle.selectableCases.count
    )

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(MenuBarIconStyle.selectableCases) { style in
                let isSelected = style == selection
                Button {
                    select(style)
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: style.systemSymbolName)
                            .font(.system(size: 22, weight: .medium))
                            .symbolRenderingMode(.monochrome)
                            .frame(height: 26)
                        Text(style.displayName)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(
                        isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(
                                isSelected ? Color.accentColor : Color(nsColor: .separatorColor),
                                lineWidth: isSelected ? 2 : 1
                            )
                    }
                }
                .buttonStyle(.plain)
                .help("Use the \(style.displayName) menu-bar icon")
                .accessibilityLabel("\(style.displayName) menu-bar icon")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

private struct LaunchAtLoginStatusNote: View {
    let status: LoginItemStatus
    let openSettings: () -> Void

    var body: some View {
        switch status {
        case .requiresApproval:
            HStack(alignment: .firstTextBaseline) {
                Label(
                    "macOS needs your approval: turn KeyFlow on in System Settings › General › Login Items.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                Spacer()
                Button("Open Login Items…", action: openSettings)
            }
        case .unavailable:
            Label(
                "macOS could not register this copy of KeyFlow. Move KeyFlow to the Applications folder and try again.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(.orange)
        case .enabled, .disabled:
            EmptyView()
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let requestTitle: String
    let request: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: granted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.title2)
                .foregroundStyle(granted ? .green : .orange)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("Granted").foregroundStyle(.green)
            } else {
                Button(requestTitle, action: request)
            }
        }
        .padding(.vertical, 4)
    }
}
