import Foundation

@testable import KeyFlowApp

/// A single-instance lock path in a unique temporary folder, so tests never
/// touch the real lock beside the user's configuration.
@MainActor
struct TemporaryInstanceLock {
    let directory: URL

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyFlow-InstanceLock-\(UUID().uuidString)", isDirectory: true)
    }

    var url: URL { directory.appendingPathComponent(".instance.lock") }

    func makeLock() -> SingleInstanceLock { SingleInstanceLock(url: url) }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

@MainActor
final class RecordingDuplicateInstanceHandler: DuplicateInstanceHandling {
    private(set) var launches: [pid_t?] = []

    func handleDuplicateLaunch(heldBy processIdentifier: pid_t?) {
        launches.append(processIdentifier)
    }
}

/// Stands in for the KeyFlow windows: which one is key, and the alerts shown.
@MainActor
final class RecordingAlertSurface: ConfigurationAlertSurface {
    var keyWindowRole: KeyFlowWindowRole?
    private(set) var presented: [ConfigurationAlert] = []
    private(set) var showMainWindowCount = 0
    private var completions: [@MainActor (ConfigurationAlertResponse) -> Void] = []

    var isShowingAlert: Bool { !completions.isEmpty }

    func present(
        _ alert: ConfigurationAlert,
        completion: @escaping @MainActor (ConfigurationAlertResponse) -> Void
    ) -> Bool {
        guard keyWindowRole != nil else { return false }
        presented.append(alert)
        completions.append(completion)
        return true
    }

    func showMainWindow() {
        showMainWindowCount += 1
    }

    /// Clicks a button on the alert shown most recently.
    func respond(_ response: ConfigurationAlertResponse) {
        guard !completions.isEmpty else { return }
        completions.removeLast()(response)
    }
}

extension KeyFlowApplicationDelegate {
    /// A delegate whose single-instance lock is on a temporary path, created
    /// only if the test launches it.
    convenience init(model: AppModel) {
        self.init(
            model: model,
            instanceLock: TemporaryInstanceLock().makeLock(),
            duplicateInstanceHandler: RecordingDuplicateInstanceHandler()
        )
    }
}
