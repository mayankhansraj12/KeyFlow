import KeyFlowCore
import SwiftUI

/// Overview: whether KeyFlow is working, what needs attention, each feature at
/// a glance, the most-used switches, and recent activity.
struct OverviewView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: SoftwareUpdateController
    @Environment(\.keyFlowNavigate) private var navigate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.secureInputMonitor) private var secureInput
    @Environment(\.launchHealth) private var launchHealth
    @Environment(\.whatsNew) private var whatsNew

    var body: some View {
        let status = model.runtimeStatus
        let overview = OverviewPresentation(inputs(status: status))
        SettingsPage("Overview") {
            hero(status)
            if let launchHealth {
                SafeStartBanner(recorder: launchHealth) { model.setPaused(false) }
            }
            if let secureInput {
                SecureInputBanner(monitor: secureInput)
            }
            if let keepAwake = model.keepAwakeController {
                KeepAwakeBanner(controller: keepAwake)
            }
            if let whatsNew {
                WhatsNewBanner(controller: whatsNew)
            }
            if !overview.attention.isEmpty {
                OverviewAttentionList(items: overview.attention, perform: perform)
            }
            features(overview.features)
            quickSettings
            recentActivity
        }
    }

    private func hero(_ status: RuntimeStatusPresentation) -> some View {
        HStack(alignment: .center, spacing: KFSpacing.l) {
            IconTile(systemImage: status.tone.symbol, size: .large, tone: status.tone)
            VStack(alignment: .leading, spacing: KFSpacing.xs) {
                Text(status.title).font(.kfHero)
                Text(status.detail)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: KFSpacing.m)
            if status.canTogglePause {
                Button(model.isPaused ? "Resume" : "Pause") { model.setPaused(!model.isPaused) }
                    .controlSize(.large)
            }
        }
        .padding(KFSpacing.l)
        .kfCard()
    }

    private func features(_ cards: [OverviewPresentation.FeatureCard]) -> some View {
        let available = cards.filter { MainWindowView.availableSections.contains($0.section) }
        return VStack(alignment: .leading, spacing: KFLayout.sectionHeaderGap) {
            Text("Features").font(.kfSectionHeader).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, KFSpacing.xs)
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: KFSpacing.m), GridItem(.flexible(), spacing: KFSpacing.m)],
                spacing: KFSpacing.m
            ) {
                ForEach(available) { card in
                    OverviewFeatureCard(card: card) { navigate(card.section) }
                }
            }
        }
    }

    private var quickSettings: some View {
        SettingsSection("Quick Settings") {
            SettingsToggleRow(
                title: "Window Switcher",
                detail: "Swipe sideways with four fingers to switch windows.",
                isOn: Binding(
                    get: { model.gestureSettings.interactiveWindowSwitcherEnabled },
                    set: { model.setInteractiveWindowSwitcherEnabled($0) }
                )
            )
            .disabled(!model.isConfigurationEditable)
            SettingsToggleRow(
                title: "Volume gesture",
                detail: "Swipe up or down to change the volume.",
                isOn: Binding(
                    get: { model.gestureSettings.volumeAdjustment.isEnabled },
                    set: { model.setVolumeAdjustmentEnabled($0) }
                )
            )
            .disabled(!model.isConfigurationEditable)
            SettingsToggleRow(
                title: "Launch KeyFlow at login",
                isOn: Binding(get: { model.launchAtLoginEnabled }, set: { model.setLaunchAtLogin($0) })
            )
        }
    }

    private var recentActivity: some View {
        SettingsSection("Recent Activity") {
            if model.activities.isEmpty {
                SettingsRow("Nothing yet", detail: "Shortcuts and gestures you use appear here.")
            } else {
                ForEach(Array(model.activities.prefix(3))) { record in
                    SettingsRow(record.mappingName, detail: "\(record.trigger) · \(record.action)") {
                        switch record.outcome {
                        case .succeeded: StatusBadge("Done", tone: .positive)
                        case .failed: StatusBadge("Failed", tone: .critical)
                        }
                    }
                }
            }
        } accessory: {
            Button("Show All") { navigate(.activity) }
                .buttonStyle(.link)
        }
    }

    private func perform(_ action: OverviewPresentation.Action) {
        switch action {
        case let .open(section):
            navigate(section)
        case .openLoginItems: model.openLoginItemsSettings()
        case .relaunch: model.relaunchToApplyDockVisibility()
        case .openGestureStudio: openWindow(id: KeyFlowWindowID.gestureStudio)
        }
    }

    private func inputs(status: RuntimeStatusPresentation) -> OverviewPresentation.Inputs {
        let shortcuts = model.mappings.filter { $0.trigger.kind.isKeyboardFamily }
        let settings = model.gestureSettings
        let calibration = GestureCalibrationStatus(profile: settings.calibrationProfile, systemVersion: .current)
        let features: [(String, Bool)] = [
            ("Volume", settings.volumeAdjustment.isEnabled), ("Mute", settings.mute.isEnabled),
            ("Play/Pause", settings.playPause.isEnabled), ("Screenshot", settings.screenshot.isEnabled),
            ("Custom Screenshot", settings.customScreenshot.isEnabled),
        ]
        let updateTitle = SoftwareUpdatePresentation.menuItemTitle(for: updates.state)
        return OverviewPresentation.Inputs(
            runtime: status,
            shortcutCount: shortcuts.count,
            enabledShortcutCount: shortcuts.filter(\.isEnabled).count,
            conflictCount: model.conflictingMappingIDs.count,
            enabledGestureFeatures: features.filter(\.1).map(\.0),
            windowSwitcherEnabled: settings.interactiveWindowSwitcherEnabled,
            customGestureCount: settings.customGestures.count,
            enabledCustomGestureCount: settings.customGestures.filter(\.isEnabled).count,
            needsRetestCount: settings.customGestures.filter { $0.qualification.state == .needsRetest }.count,
            calibrationSummary: calibration.canReset ? calibration.summary : "Using KeyFlow defaults",
            calibrationReviewRecommended: calibration.reviewNote != nil,
            accessibilityMissing: !model.accessibilityGranted || !model.postEventGranted,
            inputMonitoringRequired: model.engineStatus == .permissionRequired("Input Monitoring"),
            loginItemNeedsApproval: model.launchAtLoginStatus == .requiresApproval,
            dockRelaunchPending: model.dockVisibilityRequiresRelaunch,
            updateAvailableTitle: updateTitle,
            updateSummary: updateTitle == nil
                ? SoftwareUpdatePresentation(state: updates.state, installedVersion: updates.configuration.version)
                    .title : "Update available"
        )
    }
}
