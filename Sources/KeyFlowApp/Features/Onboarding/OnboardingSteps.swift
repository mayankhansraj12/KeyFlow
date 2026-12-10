import SwiftUI

/// Step 1: what KeyFlow does.
struct OnboardingWelcomeStep: View {
    var body: some View {
        VStack(spacing: KFSpacing.l) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)
            Text("Welcome to KeyFlow").font(.kfHero)
            Text("Open apps with a keystroke, control your Mac from the trackpad, and glide between windows.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: KFSpacing.m) {
                feature(.shortcuts, "Open any app with a keyboard shortcut.")
                feature(.gestures, "Change the volume, mute, or capture the screen with a gesture.")
                feature(.windowSwitcher, "Swipe with four fingers to switch windows.")
            }
            .padding(.top, KFSpacing.s)
            Text("KeyFlow works entirely on this Mac. No account, no analytics.")
                .font(.kfRowDetail)
                .foregroundStyle(.secondary)
        }
    }

    private func feature(_ section: MainSection, _ text: String) -> some View {
        HStack(spacing: KFSpacing.m) {
            IconTile(systemImage: section.systemImage, size: .medium)
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Text(section.title).font(.kfRowTitle.weight(.medium))
                Text(text).font(.kfRowDetail).foregroundStyle(.secondary)
            }
        }
    }
}

/// Step 2: the permissions KeyFlow needs, granted here or later.
struct OnboardingPermissionsStep: View {
    @EnvironmentObject private var model: AppModel
    @State private var hasRequested = false

    var body: some View {
        VStack(alignment: .leading, spacing: KFSpacing.l) {
            Text("Allow KeyFlow to Respond to Input").font(.kfHero)
            Text("macOS asks before any app can respond to your keyboard. Grant access now, or later in Permissions.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SettingsSection {
                ForEach(items) { item in
                    PermissionRow(item: item) { request(item.kind) }
                }
            }
            if hasRequested {
                InlineBanner(
                    tone: .info,
                    title: "macOS opens System Settings",
                    message: "Turn on KeyFlow there, then come back."
                )
            }
        }
    }

    private var items: [PermissionItem] {
        PermissionPresentation.items(for: model.permissionStatus).filter { item in
            item.kind != .inputMonitoring || model.engineStatus == .permissionRequired("Input Monitoring")
        }
    }

    private func request(_ kind: PermissionItem.Kind) {
        hasRequested = true
        switch kind {
        case .accessibility: model.requestAccessibilityPermission()
        case .screenRecording: model.requestScreenRecordingPermission()
        case .inputMonitoring: model.requestInputMonitoringPermission()
        }
    }
}

/// Step 3: turn on the most useful features right away.
struct OnboardingFeaturesStep: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: KFSpacing.l) {
            Text("Choose What to Turn On").font(.kfHero)
            SettingsSection(footer: trackpadNote) {
                SettingsToggleRow(
                    title: "Volume gesture",
                    detail: "Swipe up or down with four fingers.",
                    systemImage: "speaker.wave.3.fill",
                    isOn: Binding(
                        get: { model.gestureSettings.volumeAdjustment.isEnabled },
                        set: { model.setVolumeAdjustmentEnabled($0) }
                    )
                )
                .disabled(!trackpadAvailable)
                SettingsToggleRow(
                    title: "Window Switcher",
                    detail: "Swipe sideways with four fingers.",
                    systemImage: MainSection.windowSwitcher.systemImage,
                    isOn: Binding(
                        get: { model.gestureSettings.interactiveWindowSwitcherEnabled },
                        set: { model.setInteractiveWindowSwitcherEnabled($0) }
                    )
                )
                .disabled(!trackpadAvailable)
                SettingsToggleRow(
                    title: "Launch KeyFlow at login",
                    systemImage: "power",
                    isOn: Binding(get: { model.launchAtLoginEnabled }, set: { model.setLaunchAtLogin($0) })
                )
            }
            Text("KeyFlow lives in the menu bar. Pause it there anytime.")
                .font(.kfRowDetail)
                .foregroundStyle(.secondary)
        }
    }

    private var trackpadAvailable: Bool {
        switch model.multitouchStatus {
        case .running, .starting: true
        case .unavailable, .failed: false
        }
    }

    private var trackpadNote: String? {
        switch model.multitouchStatus {
        case let .unavailable(issue), let .failed(issue):
            "Trackpad gestures are unavailable: \(issue.userFacingDescription)."
        case .running, .starting: nil
        }
    }
}
