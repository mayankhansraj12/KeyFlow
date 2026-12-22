import AppKit
import KeyFlowCore

@MainActor
final class KeyFlowApplicationDelegate: NSObject, NSApplicationDelegate {
    /// How long a new copy waits for a previous copy to finish exiting (a Dock
    /// relaunch or a quick quit-and-reopen) before treating it as a duplicate.
    static let instanceLockGracePeriod: Duration = .seconds(5)

    let model: AppModel
    /// Checks GitHub Releases for signed updates once input has started.
    let softwareUpdate: SoftwareUpdateController
    private var softwareUpdatePresenter: SoftwareUpdateWindowPresenter?
    /// Offers the release notes once after an update; absent in tests that
    /// don't cover it.
    let whatsNew: WhatsNewController?
    private var whatsNewPresenter: WhatsNewWindowPresenter?
    /// Names keys by the user's keyboard layout; absent in tests, whose key
    /// names must not depend on the Mac they run on.
    private let keyNames: KeyboardLayoutNames?
    /// Watches for Secure Input, which hides key presses from keyboard shortcuts.
    let secureInput = SecureInputMonitor()
    /// Starts KeyFlow paused after repeated launches that never ran healthily.
    let launchHealth: LaunchHealthRecorder
    /// Tells the runtime which app is frontmost, for per-app rules.
    let frontmostApplication = FrontmostApplicationMonitor()
    /// Routes opt-in keyflow:// links to sequences.
    let externalTriggers = ExternalTriggerRouter()
    /// Maps Caps Lock to F18 while Hyper Key is on.
    let hyperKey = HyperKeyRemapper()
    /// Presents configuration alerts in whichever KeyFlow window is key.
    let windowAlerts = KeyFlowWindowAlertSurface()
    private let instanceLock: SingleInstanceLock
    private let duplicateInstanceHandler: any DuplicateInstanceHandling
    private let instanceLockGracePeriod: Duration
    private(set) var configurationAlerts: ConfigurationAlertPresenter?
    private(set) var startupTask: Task<Void, Never>?
    private(set) var terminationTask: Task<Void, Never>?
    /// Whether another process held the single-instance lock at launch.
    private(set) var isDuplicateInstance = false

    override init() {
        let model = AppModel(
            repository: ConfigurationRepository(),
            permissionService: SystemPermissionService(),
            loginItemService: SystemLoginItemService(),
            configurationSaveDelay: .milliseconds(750)
        )
        self.model = model
        // Relaunching goes through the normal quit path, so pending
        // configuration writes are flushed before the new version starts.
        softwareUpdate = .system { try model.applicationPresentation.relaunch() }
        whatsNew = .system(configuration: softwareUpdate.configuration)
        keyNames = .shared
        instanceLock = SingleInstanceLock(url: SingleInstanceLock.defaultURL())
        duplicateInstanceHandler = SystemDuplicateInstanceHandler()
        instanceLockGracePeriod = Self.instanceLockGracePeriod
        launchHealth = LaunchHealthRecorder(defaults: .standard)
        super.init()
    }

    /// Tests pass a lock on a temporary path, never the real one.
    init(
        model: AppModel,
        instanceLock: SingleInstanceLock,
        duplicateInstanceHandler: any DuplicateInstanceHandling,
        instanceLockGracePeriod: Duration = KeyFlowApplicationDelegate.instanceLockGracePeriod,
        softwareUpdate: SoftwareUpdateController = .unavailable("Updates are not used in this configuration."),
        whatsNew: WhatsNewController? = nil,
        keyNames: KeyboardLayoutNames? = nil
    ) {
        self.model = model
        self.softwareUpdate = softwareUpdate
        self.whatsNew = whatsNew
        self.keyNames = keyNames
        self.instanceLock = instanceLock
        self.duplicateInstanceHandler = duplicateInstanceHandler
        self.instanceLockGracePeriod = instanceLockGracePeriod
        launchHealth = .ephemeral()
        super.init()
    }

    func applicationWillFinishLaunching(_: Notification) {
        guard ApplicationPresentationDefaults.shouldHideFromDockAtLaunch else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    /// Takes the single-instance lock before anything starts the keyboard tap
    /// or the multitouch provider; a second copy starts neither.
    func applicationDidFinishLaunching(_: Notification) {
        guard startupTask == nil else { return }
        if configurationAlerts == nil {
            let presenter = ConfigurationAlertPresenter(model: model, surface: windowAlerts)
            windowAlerts.onKeyWindowChanged = { [weak presenter] in presenter?.keyWindowChanged() }
            configurationAlerts = presenter
        }
        startupTask = Task { [weak self] in
            guard let self else { return }
            switch await instanceLock.acquire(gracePeriod: instanceLockGracePeriod) {
            case .acquired:
                break
            case let .unavailable(code):
                KeyFlowLog.application.error(
                    "Single-instance lock unavailable (errno \(code, privacy: .public)); continuing unguarded"
                )
            case let .heldByAnotherProcess(processIdentifier):
                isDuplicateInstance = true
                duplicateInstanceHandler.handleDuplicateLaunch(heldBy: processIdentifier)
                return
            }
            keyNames?.start()
            let startPaused = launchHealth.beginLaunch()
            await model.startIfNeeded()
            if startPaused { model.setPaused(true) }
            launchHealth.scheduleHealthyCheck(after: .seconds(SafeStartPolicy.healthySeconds)) { [model] in
                model.engineStatus == .running
            }
            model.installEmergencyPause()
            model.installAutomation()
            model.installHyperKey(hyperKey)
            let runtime = model.runtime
            frontmostApplication.onChange = { runtime.setFrontmostApplication($0) }
            frontmostApplication.start()
            startSecureInputMonitoring()
            startWhatsNew()
            startSoftwareUpdates()
        }
    }

    /// Only the copy that owns the instance lock records its build.
    private func startWhatsNew() {
        guard let whatsNew else { return }
        if whatsNewPresenter == nil, let notes = whatsNew.notes {
            let presenter = WhatsNewWindowPresenter(version: whatsNew.version, notes: notes)
            whatsNew.presenter = presenter
            whatsNewPresenter = presenter
        }
        whatsNew.start(observing: model)
    }

    private func startSecureInputMonitoring() {
        let runtime = model.runtime
        secureInput.onActivated = { runtime.resetTransientInput() }
        secureInput.start()
    }

    /// Only the copy that owns the instance lock checks for updates, after its
    /// input engines have started.
    private func startSoftwareUpdates() {
        if softwareUpdatePresenter == nil {
            let presenter = SoftwareUpdateWindowPresenter(updates: softwareUpdate)
            softwareUpdate.presenter = presenter
            softwareUpdatePresenter = presenter
        }
        softwareUpdate.start()
    }

    func application(_: NSApplication, open urls: [URL]) {
        guard !isDuplicateInstance else { return }
        Task {
            for url in urls { await externalTriggers.handle(url, model: model) }
        }
    }

    func applicationWillTerminate(_: Notification) {
        guard !isDuplicateInstance else { return }
        hyperKey.setActive(false)
        launchHealth.markQuit()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requestTermination { sender.reply(toApplicationShouldTerminate: $0) }
    }

    /// Defers quit, logout, shutdown and relaunch until pending configuration
    /// writes finish (bounded), so an edit made just before quitting is kept.
    func requestTermination(
        timeout: Duration = .seconds(3),
        reply: @escaping @MainActor (Bool) -> Void
    ) -> NSApplication.TerminateReply {
        guard terminationTask == nil else { return .terminateLater }
        guard model.hasPendingConfigurationSave else { return .terminateNow }
        terminationTask = Task { [model] in
            _ = await model.flushPendingConfigurationSave(timeout: timeout)
            reply(true)
        }
        return .terminateLater
    }
}
