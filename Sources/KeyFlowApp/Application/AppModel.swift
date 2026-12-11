import AppKit
import Combine
import Foundation
import KeyFlowCore
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var mappings: [Mapping] = []
    @Published private(set) var revision = 0
    @Published private(set) var engineStatus: KeyboardEngineStatus = .stopped
    @Published private(set) var activities: [ActivityRecord] = []
    @Published private(set) var multitouchStatus: MultitouchProviderStatus = .starting
    @Published private(set) var rawTouchContactCount = 0
    @Published private(set) var windowSwitcherPreferences: WindowSwitcherPreferences = .default
    @Published private(set) var gestureSettings: GestureSettings = .default
    @Published private(set) var applicationPreferences: ApplicationPreferences = .default
    @Published var dockVisibilityRequiresRelaunch = false
    @Published private(set) var macOSScreenshotDestinationDescription: String
    @Published private(set) var permissionStatus: PermissionStatus
    @Published private(set) var launchAtLoginStatus: LoginItemStatus
    @Published var isPaused = false
    @Published var isRecording = false
    @Published var selectedMappingID: UUID?
    @Published var errorMessage: String?
    @Published var configurationNotice: String?
    @Published var configurationStatus: ConfigurationStatus = .loading

    let repository: ConfigurationPersistence
    private let permissionService: any PermissionServicing
    let loginItemService: any LoginItemServicing
    let actionExecutor: any ActionExecuting
    let runtime: any RuntimeControlling
    let diagnosticsExporter: any DiagnosticsExporting
    let windowSwitcher: any WindowSwitching
    let applicationPresentation: any ApplicationPresentationControlling
    var runtimePublication = RuntimePublicationState()
    let inputRecovery: InputRecoveryCoordinator
    private var started = false
    var interactiveWindowSwitcher: (session: WindowSwitcherSession, startedAt: Date)?
    private var continuousVolumeStartedAt: Date?
    private var continuousVolumeFailure: String?
    var customContinuousStartedAt: Date?
    var customContinuousFailure: String?
    var customVolumeAccumulator = VerticalVolumeAccumulator()
    var customWindowSwitcherSession: WindowSwitcherSession?
    var shortcutRecordingGuard = ShortcutRecordingGuard()

    init(
        repository: any ConfigurationStoring,
        permissionService: any PermissionServicing,
        loginItemService: any LoginItemServicing,
        actionExecutor: (any ActionExecuting)? = nil,
        runtime: (any RuntimeControlling)? = nil,
        diagnosticsExporter: (any DiagnosticsExporting)? = nil,
        windowSwitcher: (any WindowSwitching)? = nil,
        applicationPresentation: (any ApplicationPresentationControlling)? = nil,
        configurationSaveDelay: Duration? = nil,
        inputRecovery: InputRecoveryCoordinator? = nil,
        syntheticMarker: Int64 = Int64.random(in: 1...Int64.max)
    ) {
        self.repository = ConfigurationPersistence(store: repository, coalescingDelay: configurationSaveDelay)
        self.permissionService = permissionService
        self.loginItemService = loginItemService
        self.actionExecutor = actionExecutor ?? ActionExecutor(syntheticMarker: syntheticMarker)
        self.runtime = runtime ?? AppRuntimeController(syntheticMarker: syntheticMarker)
        self.diagnosticsExporter = diagnosticsExporter ?? SystemDiagnosticsExporter()
        self.windowSwitcher = windowSwitcher ?? WindowSwitcherController()
        self.applicationPresentation = applicationPresentation ?? SystemApplicationPresentationController()
        self.inputRecovery = inputRecovery ?? InputRecoveryCoordinator()
        permissionStatus = permissionService.currentStatus()
        launchAtLoginStatus = loginItemService.status
        macOSScreenshotDestinationDescription = SystemScreenshotSettings.destinationDescription()
        configureRuntimeCallbacks()
        configurePersistenceCallbacks()
    }

    func startIfNeeded() async {
        guard !started else { return }
        started = true
        await loadConfiguration()
        refreshSystemScreenshotDestination()
        publishRuntimeSnapshot()
        refreshPermissions(restartRuntime: false)
        runtime.start()
        inputRecovery.start(handler: self)
    }

    func installLoadedConfiguration(_ configuration: KeyFlowConfiguration) {
        mappings = configuration.mappings
        revision = configuration.revision
        windowSwitcherPreferences = configuration.windowSwitcherPreferences
        gestureSettings = configuration.gestureSettings
        applicationPreferences = configuration.applicationPreferences
        windowSwitcher.update(preferences: configuration.windowSwitcherPreferences)
        windowSwitcher.update(appearance: configuration.windowSwitcherPreferences.appearance)
        actionExecutor.updateVolumeHUDAppearance(configuration.gestureSettings.volumePreferences.hudAppearance)
        actionExecutor.updateVolumeHUDPercentageAlignment(
            configuration.gestureSettings.volumePreferences.percentageAlignment
        )
        refreshWindowSwitcherAvailability()
        if !mappings.contains(where: { $0.id == selectedMappingID }) {
            selectedMappingID = mappings.first(where: { $0.trigger.kind == .keyboard })?.id
        }
    }

    func addMapping() {
        addKeyboardMapping()
    }

    func addKeyboardMapping() {
        let mapping = Mapping.newMapping()
        mappings.append(mapping)
        selectedMappingID = mapping.id
        commitChanges()
    }

    func chooseApplication(forMappingID mappingID: UUID) {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application"
        panel.prompt = "Choose Application"
        panel.message = "Select the application this keyboard shortcut should open."
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setApplication(url, forMappingID: mappingID)
    }

    func setApplication(_ url: URL, forMappingID mappingID: UUID) {
        guard let selection = ApplicationSelection.selection(for: url) else {
            errorMessage = "Choose a valid macOS application."
            return
        }
        updateMapping(id: mappingID) { mapping in
            mapping.action = .init(
                kind: .launchApplication,
                value: selection.bundleIdentifier ?? selection.url.path
            )
            mapping.name = "Open \(selection.name)"
        }
    }

    func setVolumeAdjustmentEnabled(_ enabled: Bool) {
        if enabled, !gestureSettings.volumeAdjustment.trigger.isAvailableForVolumeAdjustment {
            gestureSettings.volumeAdjustment.trigger = .fourFinger
        }
        gestureSettings.volumeAdjustment.isEnabled = enabled
        commitChanges()
    }

    func setVolumeAdjustmentTrigger(_ trigger: VerticalGestureTrigger) {
        guard trigger.isAvailableForVolumeAdjustment else {
            errorMessage = "Volume Adjustment supports four- or five-finger swipes."
            return
        }
        gestureSettings.volumeAdjustment.trigger = trigger
        commitChanges()
    }

    func setVolumeAdjustmentSpeed(_ speedMultiplier: Double) {
        gestureSettings.volumePreferences.speedMultiplier = min(max(speedMultiplier, 0.5), 2.5)
        commitChanges()
    }

    func setVolumeResponseMilliseconds(_ milliseconds: Int) {
        gestureSettings.volumePreferences = VolumeAdjustmentPreferences(
            speedMultiplier: gestureSettings.volumePreferences.speedMultiplier,
            responseMilliseconds: milliseconds,
            stepPercentage: gestureSettings.volumePreferences.stepPercentage,
            hudAppearance: gestureSettings.volumePreferences.hudAppearance,
            percentageAlignment: gestureSettings.volumePreferences.percentageAlignment
        )
        commitChanges()
    }

    func setVolumeStepPercentage(_ percentage: Int) {
        gestureSettings.volumePreferences = VolumeAdjustmentPreferences(
            speedMultiplier: gestureSettings.volumePreferences.speedMultiplier,
            responseMilliseconds: gestureSettings.volumePreferences.responseMilliseconds,
            stepPercentage: percentage,
            hudAppearance: gestureSettings.volumePreferences.hudAppearance,
            percentageAlignment: gestureSettings.volumePreferences.percentageAlignment
        )
        commitChanges()
    }

    func updateVolumeHUDAppearance(_ mutation: (inout OverlayAppearancePreferences) -> Void) {
        mutation(&gestureSettings.volumePreferences.hudAppearance)
        let appearance = gestureSettings.volumePreferences.hudAppearance
        gestureSettings.volumePreferences.hudAppearance = OverlayAppearancePreferences(
            theme: appearance.theme,
            surfaceStyle: appearance.surfaceStyle,
            backgroundColor: appearance.backgroundColor,
            accent: appearance.accent,
            customAccentColor: appearance.customAccentColor,
            backgroundOpacity: appearance.backgroundOpacity,
            cornerRadius: appearance.cornerRadius,
            showsBorder: appearance.showsBorder
        )
        actionExecutor.updateVolumeHUDAppearance(gestureSettings.volumePreferences.hudAppearance)
        commitChanges()
    }

    func setVolumeHUDPercentageAlignment(_ alignment: SoundBarPercentageAlignment) {
        gestureSettings.volumePreferences.percentageAlignment = alignment
        actionExecutor.updateVolumeHUDPercentageAlignment(alignment)
        commitChanges()
    }

    func resetVolumeHUDAppearance() {
        gestureSettings.volumePreferences.hudAppearance = .default
        gestureSettings.volumePreferences.percentageAlignment = .left
        actionExecutor.updateVolumeHUDAppearance(.default)
        actionExecutor.updateVolumeHUDPercentageAlignment(.left)
        commitChanges()
    }

    func previewVolumeHUD() {
        actionExecutor.previewVolumeHUD()
    }

    func setGestureFeatureEnabled(_ feature: GestureFeature, enabled: Bool) {
        if enabled {
            let trigger = discreteSetting(for: feature).trigger
            if let owner = gestureSettings.owner(of: trigger, excluding: feature) {
                errorMessage = "\(trigger.displayName) is already used by \(owner.displayName)."
                return
            }
        }
        mutateDiscreteSetting(for: feature) { $0.isEnabled = enabled }
        commitChanges()
    }

    func setGestureFeatureTrigger(_ feature: GestureFeature, trigger: DiscreteGestureTrigger) {
        if let owner = gestureSettings.owner(of: trigger, excluding: feature) {
            errorMessage = "\(trigger.displayName) is already used by \(owner.displayName)."
            return
        }
        mutateDiscreteSetting(for: feature) { $0.trigger = trigger }
        commitChanges()
    }

    func setInteractiveWindowSwitcherEnabled(_ enabled: Bool) {
        gestureSettings.interactiveWindowSwitcherEnabled = enabled
        refreshWindowSwitcherAvailability()
        commitChanges()
    }

    func setScreenshotStorageMode(_ mode: ScreenshotStorageMode) {
        if mode == .customFolder,
            gestureSettings.screenshotStorage.customFolderPath?.isEmpty != false
        {
            chooseScreenshotFolder()
            return
        }
        gestureSettings.screenshotStorage.mode = mode
        commitChanges()
    }

    func setAdditionalScreenshotCopyEnabled(_ enabled: Bool) {
        gestureSettings.screenshotStorage.saveAdditionalCopy = enabled
        commitChanges()
    }

    func chooseScreenshotFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Screenshot Folder"
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if let path = gestureSettings.screenshotStorage.customFolderPath {
            panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setCustomScreenshotFolder(url)
    }

    func setCustomScreenshotFolder(_ url: URL) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            errorMessage = "Choose an existing folder for screenshots."
            return
        }
        gestureSettings.screenshotStorage.customFolderPath = url.standardizedFileURL.path
        gestureSettings.screenshotStorage.mode = .customFolder
        commitChanges()
    }

    func refreshSystemScreenshotDestination() {
        macOSScreenshotDestinationDescription = SystemScreenshotSettings.destinationDescription()
    }

    func deleteMapping(id: UUID) {
        mappings.removeAll { $0.id == id }
        selectedMappingID = mappings.first(where: { $0.trigger.kind == .keyboard })?.id
        commitChanges()
    }

    func updateMapping(id: UUID, mutation: (inout Mapping) -> Void) {
        guard let index = mappings.firstIndex(where: { $0.id == id }) else { return }
        mutation(&mappings[index])
        mappings[index].updatedAt = .now
        commitChanges()
    }

    func updateWindowSwitcherPreferences(_ mutation: (inout WindowSwitcherPreferences) -> Void) {
        mutation(&windowSwitcherPreferences)
        windowSwitcher.update(preferences: windowSwitcherPreferences)
        windowSwitcher.update(appearance: windowSwitcherPreferences.appearance)
        commitChanges()
    }

    func resetWindowSwitcherPreferences() {
        windowSwitcherPreferences = .default
        windowSwitcher.update(preferences: windowSwitcherPreferences)
        windowSwitcher.update(appearance: windowSwitcherPreferences.appearance)
        commitChanges()
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        runtime.setPaused(paused || isRecording)
    }

    func testMapping(_ mapping: Mapping) {
        guard MappingValidator.validate(mapping).isEmpty else {
            errorMessage = "Fix this mapping before testing it."
            return
        }
        guard mapping.action.kind != .windowSwitcher else {
            errorMessage = "Use the four-finger horizontal gesture to test the interactive window switcher."
            return
        }
        Task { await execute(mapping) }
    }

    func clearActivity() {
        activities.removeAll()
    }

    func requestAccessibilityPermission() {
        permissionService.request(.accessibility)
        refreshPermissions()
    }

    func requestInputMonitoringPermission() {
        permissionService.request(.inputMonitoring)
        refreshPermissions()
    }

    func requestScreenRecordingPermission() {
        permissionService.request(.screenRecording)
        refreshPermissions()
    }

    func refreshPermissions() {
        refreshPermissions(restartRuntime: true)
    }

    func resetAccessibilityRegistration() {
        resetRegistration(for: .accessibility)
    }

    func resetInputMonitoringRegistration() {
        resetRegistration(for: .inputMonitoring)
    }

    func resetScreenRecordingRegistration() {
        resetRegistration(for: .screenRecording)
    }

    func revealApplicationInFinder() {
        permissionService.revealApplicationInFinder()
    }

    var accessibilityGranted: Bool { permissionStatus.accessibilityGranted }
    var inputMonitoringGranted: Bool { permissionStatus.inputMonitoringGranted }
    var postEventGranted: Bool { permissionStatus.postEventGranted }
    var screenRecordingGranted: Bool { permissionStatus.screenRecordingGranted }
    var conflictingMappingIDs: Set<UUID> {
        MappingCollectionValidator.conflictingMappingIDs(in: mappings)
    }

    func discreteSetting(for feature: GestureFeature) -> GestureFeatureSetting<DiscreteGestureTrigger> {
        switch feature {
        case .mute: gestureSettings.mute
        case .playPause: gestureSettings.playPause
        case .screenshot: gestureSettings.screenshot
        case .customScreenshot: gestureSettings.customScreenshot
        }
    }

    func refreshLaunchAtLoginStatus() {
        let status = loginItemService.status
        if launchAtLoginStatus != status { launchAtLoginStatus = status }
    }

    func setHiddenFromDock(_ hidden: Bool) {
        applicationPreferences.hideFromDock = hidden
        dockVisibilityRequiresRelaunch = applicationPresentation.isHiddenFromDock != hidden
        commitChanges()
    }

    func setMenuBarIconStyle(_ style: MenuBarIconStyle) {
        guard applicationPreferences.menuBarIconStyle != style else { return }
        applicationPreferences.menuBarIconStyle = style
        commitChanges()
    }

    func relaunchToApplyDockVisibility() {
        Task { [weak self] in
            guard let self else { return }
            do {
                await repository.flush()
                try await repository.save(currentConfiguration())
                try applicationPresentation.relaunch()
            } catch {
                errorMessage = "Could not relaunch KeyFlow: \(error.localizedDescription)"
            }
        }
    }

    private func configureRuntimeCallbacks() {
        runtime.onMapping = { [weak self] mapping in
            Task { @MainActor in await self?.execute(mapping) }
        }
        runtime.onKeyboardStatus = { [weak self] status in self?.engineStatus = status }
        runtime.onMultitouchStatus = { [weak self] status in self?.multitouchStatus = status }
        runtime.onContactCountChanged = { [weak self] count in self?.rawTouchContactCount = count }
        runtime.onContinuousVolume = { [weak self] mapping, stepCount in
            self?.executeContinuousVolume(mapping, stepCount: stepCount)
        }
        runtime.onContinuousVolumeEnded = { [weak self] mapping in
            self?.finishContinuousVolume(mapping)
        }
        runtime.onInteractiveWindowSwitcher = { [weak self] mapping, event in
            self?.handleInteractiveWindowSwitcher(mapping: mapping, event: event)
        }
        runtime.onCustomGesture = { [weak self] request in
            self?.handleCustomGestureExecution(request)
        }
    }

    private func refreshPermissions(restartRuntime: Bool) {
        let previousPermissionStatus = permissionStatus
        let currentPermissionStatus = permissionService.currentStatus()
        if permissionStatus != currentPermissionStatus {
            permissionStatus = currentPermissionStatus
        }
        guard restartRuntime, started else { return }
        recoverRuntimeInput(afterPermissionChangeFrom: previousPermissionStatus)
    }

    private func resetRegistration(for permission: SystemPermission) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await permissionService.resetRegistration(for: permission)
                permissionStatus = permissionService.currentStatus()
                permissionService.openSettings(for: permission)
            } catch {
                KeyFlowLog.application.error(
                    "Permission reset failed: \(error.localizedDescription, privacy: .private)")
                errorMessage = error.localizedDescription
            }
        }
    }

    private func mutateDiscreteSetting(
        for feature: GestureFeature,
        mutation: (inout GestureFeatureSetting<DiscreteGestureTrigger>) -> Void
    ) {
        switch feature {
        case .mute: mutation(&gestureSettings.mute)
        case .playPause: mutation(&gestureSettings.playPause)
        case .screenshot: mutation(&gestureSettings.screenshot)
        case .customScreenshot: mutation(&gestureSettings.customScreenshot)
        }
    }

    private func commitChanges() {
        guard acceptsConfigurationEdits() else { return }
        revision += 1
        publishRuntimeSnapshot()
        repository.schedule(currentConfiguration())
    }

    func installPersistedGestureSettings(_ settings: GestureSettings, revision: Int) {
        gestureSettings = settings
        self.revision = revision
        publishRuntimeSnapshot()
    }

    /// Runs a one-shot action. Volume runs only through the continuous path
    /// (`executeContinuousVolume`), which records one activity per gesture.
    private func execute(_ mapping: Mapping) async {
        let startedAt = Date()
        do {
            try await actionExecutor.execute(
                mapping.action,
                screenshotStorage: gestureSettings.screenshotStorage
            )
            appendActivity(for: mapping, startedAt: startedAt, outcome: .succeeded)
        } catch {
            KeyFlowLog.actions.error("Action failed: \(error.localizedDescription, privacy: .private)")
            appendActivity(for: mapping, startedAt: startedAt, outcome: .failed(error.localizedDescription))
        }
    }

    private func executeContinuousVolume(_ mapping: Mapping, stepCount: Int) {
        if continuousVolumeStartedAt == nil {
            continuousVolumeStartedAt = .now
            continuousVolumeFailure = nil
        }
        do {
            try actionExecutor.executeContinuousVolume(
                mapping.action,
                stepCount: stepCount,
                stepPercentage: gestureSettings.volumePreferences.stepPercentage
            )
        } catch {
            if continuousVolumeFailure == nil {
                continuousVolumeFailure = error.localizedDescription
                KeyFlowLog.actions.error(
                    "Continuous volume failed: \(error.localizedDescription, privacy: .private)"
                )
            }
        }
    }

    private func finishContinuousVolume(_ mapping: Mapping) {
        guard let startedAt = continuousVolumeStartedAt else { return }
        let outcome: ActivityRecord.Outcome = continuousVolumeFailure.map(ActivityRecord.Outcome.failed) ?? .succeeded
        appendActivity(for: mapping, startedAt: startedAt, outcome: outcome)
        continuousVolumeStartedAt = nil
        continuousVolumeFailure = nil
    }

    func appendActivity(for mapping: Mapping, startedAt: Date, outcome: ActivityRecord.Outcome) {
        appendActivity(
            .init(
                timestamp: startedAt,
                mappingName: mapping.name,
                trigger: mapping.trigger.displayName,
                action: mapping.action.kind.displayName,
                outcome: outcome
            )
        )
    }

    func appendActivity(_ activity: ActivityRecord) {
        if let latest = activities.first,
            activity.timestamp.timeIntervalSince(latest.timestamp) <= 0.6,
            latest.mappingName == activity.mappingName,
            latest.trigger == activity.trigger,
            latest.action == activity.action,
            latest.outcome == activity.outcome
        {
            activities[0] = ActivityRecord(
                id: latest.id,
                timestamp: activity.timestamp,
                mappingName: latest.mappingName,
                trigger: latest.trigger,
                action: latest.action,
                outcome: latest.outcome,
                occurrenceCount: latest.occurrenceCount + activity.occurrenceCount
            )
            return
        }
        activities.insert(activity, at: 0)
        if activities.count > 100 { activities.removeLast(activities.count - 100) }
    }

}
