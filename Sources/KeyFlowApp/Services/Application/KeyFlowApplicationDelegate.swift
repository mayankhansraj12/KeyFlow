import AppKit
import KeyFlowCore

@MainActor
final class KeyFlowApplicationDelegate: NSObject, NSApplicationDelegate {
    /// How long a new copy waits for a previous copy to finish exiting (a Dock
    /// relaunch or a quick quit-and-reopen) before treating it as a duplicate.
    static let instanceLockGracePeriod: Duration = .seconds(5)

    let model: AppModel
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
        model = AppModel(
            repository: ConfigurationRepository(),
            permissionService: SystemPermissionService(),
            loginItemService: SystemLoginItemService(),
            configurationSaveDelay: .milliseconds(750)
        )
        instanceLock = SingleInstanceLock(url: SingleInstanceLock.defaultURL())
        duplicateInstanceHandler = SystemDuplicateInstanceHandler()
        instanceLockGracePeriod = Self.instanceLockGracePeriod
        super.init()
    }

    /// Tests pass a lock on a temporary path, never the real one.
    init(
        model: AppModel,
        instanceLock: SingleInstanceLock,
        duplicateInstanceHandler: any DuplicateInstanceHandling,
        instanceLockGracePeriod: Duration = KeyFlowApplicationDelegate.instanceLockGracePeriod
    ) {
        self.model = model
        self.instanceLock = instanceLock
        self.duplicateInstanceHandler = duplicateInstanceHandler
        self.instanceLockGracePeriod = instanceLockGracePeriod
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
            await model.startIfNeeded()
        }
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
