import AppKit
import Combine

/// Follows which app is frontmost through a macOS notification that needs no
/// permission. The identifier stays in memory and is never logged.
@MainActor
final class FrontmostApplicationMonitor: ObservableObject {
    @Published private(set) var bundleIdentifier: String?
    /// The last frontmost app other than KeyFlow, for the Trigger Inspector.
    @Published private(set) var lastOtherApplication: String?
    private let ownBundleIdentifier = Bundle.main.bundleIdentifier
    var onChange: ((String?) -> Void)?
    private var observer: NSObjectProtocol?
    private let center: NotificationCenter
    private let currentApplication: () -> String?

    init(
        center: NotificationCenter = NSWorkspace.shared.notificationCenter,
        currentApplication: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    ) {
        self.center = center
        self.currentApplication = currentApplication
    }

    func start() {
        guard observer == nil else { return }
        update(currentApplication())
        observer = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let identifier = application?.bundleIdentifier
            MainActor.assumeIsolated { self?.update(identifier) }
        }
    }

    func stop() {
        if let observer { center.removeObserver(observer) }
        observer = nil
    }

    func update(_ identifier: String?) {
        guard identifier != bundleIdentifier || observer == nil else { return }
        bundleIdentifier = identifier
        if let identifier, identifier != ownBundleIdentifier { lastOtherApplication = identifier }
        onChange?(identifier)
    }
}
