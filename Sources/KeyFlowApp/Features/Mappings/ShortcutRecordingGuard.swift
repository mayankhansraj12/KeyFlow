import AppKit

/// Bounds how long shortcut recording can keep every mapping paused.
///
/// Recording relies on a local key monitor, which receives nothing once KeyFlow
/// is no longer active. Ending the session when the app resigns active or after a
/// timeout means a forgotten recorder cannot leave shortcuts and gestures off.
@MainActor
final class ShortcutRecordingGuard {
    static let defaultTimeout: Duration = .seconds(15)

    private let timeout: Duration
    private let notificationCenter: NotificationCenter
    private var timeoutTask: Task<Void, Never>?
    private var resignObserver: NSObjectProtocol?

    init(
        timeout: Duration = ShortcutRecordingGuard.defaultTimeout,
        notificationCenter: NotificationCenter = .default
    ) {
        self.timeout = timeout
        self.notificationCenter = notificationCenter
    }

    var isArmed: Bool { timeoutTask != nil }

    /// Arms the guard; `expire` runs once, on timeout or when the app resigns active.
    func arm(expire: @escaping @MainActor @Sendable () -> Void) {
        disarm()
        let timeout = timeout
        timeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(for: timeout)
            } catch {
                return
            }
            self?.disarm()
            expire()
        }
        resignObserver = notificationCenter.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.disarm()
                expire()
            }
        }
    }

    func disarm() {
        timeoutTask?.cancel()
        timeoutTask = nil
        if let resignObserver {
            notificationCenter.removeObserver(resignObserver)
            self.resignObserver = nil
        }
    }
}
