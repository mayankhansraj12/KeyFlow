import AppKit
import KeyFlowCore
import SwiftUI

/// The main window: a grouped sidebar of pages and the selected page, with the
/// configuration, pause, and page-requirement banners above it.
struct MainWindowView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var navigator: MainWindowNavigator
    @State private var isShowingOnboarding = false
    private let onboardingState: any OnboardingStateStoring

    init(onboardingState: any OnboardingStateStoring = UserDefaultsOnboardingState()) {
        self.onboardingState = onboardingState
    }

    var body: some View {
        NavigationSplitView {
            MainSidebarView(selection: $navigator.selection, sections: MainWindowView.availableSections)
                .navigationSplitViewColumnWidth(
                    min: KFLayout.sidebarMin,
                    ideal: KFLayout.sidebarIdeal,
                    max: KFLayout.sidebarMax
                )
                .safeAreaInset(edge: .bottom, spacing: 0) { RuntimeStatusFooter() }
        } detail: {
            page(for: navigator.selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { banners }
        }
        .frame(minWidth: 860, minHeight: 560)
        .environment(\.keyFlowNavigate, KeyFlowNavigateAction { [navigator] in navigator.show($0) })
        .environment(\.availableSequences, model.applicationPreferences.automation.sequences)
        .textSelection(.disabled)
        .onAppear(perform: evaluateOnboarding)
        .onChange(of: model.configurationStatus) { _, _ in evaluateOnboarding() }
        .sheet(isPresented: $isShowingOnboarding) {
            OnboardingView(
                finish: {
                    onboardingState.hasCompleted = true
                    isShowingOnboarding = false
                },
                addShortcut: {
                    navigator.show(.shortcuts)
                    model.addKeyboardMapping()
                }
            )
        }
        // The single place that refreshes permissions; it restarts input after a change.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
    }

    /// Pages that exist in this build, in sidebar order.
    static let availableSections = MainSection.allCases

    private var banners: some View {
        VStack(spacing: 0) {
            ConfigurationStatusBanner()
            PausedBanner()
            PageRequirementBanner(section: navigator.selection)
        }
    }

    @ViewBuilder
    private func page(for section: MainSection) -> some View {
        let locked = section.requiresEditableConfiguration && !model.isConfigurationEditable
        Group {
            switch section {
            case .overview: OverviewView()
            case .shortcuts: MappingsView()
            case .hyperKey: HyperKeyView()
            case .windowLayouts: WindowLayoutsView()
            case .sequences: SequencesView()
            case .gestures: GestureSettingsView()
            case .soundBar: SoundBarSettingsView()
            case .windowSwitcher: WindowSwitcherSettingsView()
            case .customGestures: CustomGesturesSettingsView()
            case .calibration: GestureCalibrationSettingsView()
            case .general: GeneralSettingsView()
            case .activity: ActivityView()
            case .permissions: PermissionsView()
            case .configuration: ConfigurationTransferView()
            case .updates: UpdatesSettingsView()
            case .about: AboutView(showWelcomeGuide: { isShowingOnboarding = true })
            }
        }
        // Editors are unavailable until the configuration has loaded, or while
        // it is read-only, so no edit is silently discarded.
        .disabled(locked)
    }

    private func evaluateOnboarding() {
        let decision = OnboardingPolicy.decision(
            hasCompleted: onboardingState.hasCompleted,
            configurationIsReady: model.configurationStatus == .ready,
            isUntouchedConfiguration: model.revision == 0 && model.mappings.isEmpty
                && model.gestureSettings == .default
        )
        switch decision {
        case .present: isShowingOnboarding = true
        case .markCompleted: onboardingState.hasCompleted = true
        case .undecided, .none: break
        }
    }
}

/// A notice at the top of a page whose feature is missing a permission or the
/// trackpad.
private struct PageRequirementBanner: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.keyFlowNavigate) private var navigate
    let section: MainSection

    var body: some View {
        if let requirement = FeatureRequirementPresentation.requirement(
            for: section,
            engineStatus: model.engineStatus,
            multitouchStatus: model.multitouchStatus,
            screenRecordingGranted: model.screenRecordingGranted
        ) {
            InlineBanner(
                tone: requirement.tone,
                title: requirement.title,
                message: requirement.message,
                style: .window
            ) {
                if let title = requirement.actionTitle {
                    Button(title) { perform(requirement.action) }
                }
            }
        }
    }

    private func perform(_ action: FeatureRequirement.Action?) {
        switch action {
        case .openPermissions: navigate(.permissions)
        case .grantScreenRecording: model.requestScreenRecordingPermission()
        case nil: break
        }
    }
}
