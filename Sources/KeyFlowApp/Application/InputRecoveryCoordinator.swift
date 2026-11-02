import Foundation

@MainActor
protocol InputRecoveryHandling: AnyObject {
    /// True while the keyboard tap is not running; recovery then runs on the short
    /// interval so a permission granted in System Settings takes effect promptly.
    var inputRecoveryIsUrgent: Bool { get }
    /// Refreshes permission state and restarts input that is not running.
    func recoverInput()
    func suspendInputForSystemSleep()
    func restartMultitouchInput()
}

/// Keeps input alive for a menu-bar app that may never open a window: periodic
/// recovery, suspension before sleep, and debounced provider restarts after wake or
/// a trackpad change.
@MainActor
final class InputRecoveryCoordinator {
    struct Timing: Sendable {
        var urgentInterval: Duration = .seconds(5)
        var healthCheckInterval: Duration = .seconds(15)
        /// Wake and device notifications arrive in bursts, before devices settle.
        var restartDelay: Duration = .seconds(1)
    }

    private let observer: any SystemInputLifecycleObserving
    private let timing: Timing
    private weak var handler: (any InputRecoveryHandling)?
    private var loop: Task<Void, Never>?
    private var pendingRestart: Task<Void, Never>?

    init(
        observer: any SystemInputLifecycleObserving = SystemInputLifecycleObserver(),
        timing: Timing = Timing()
    ) {
        self.observer = observer
        self.timing = timing
    }

    var isRunning: Bool { loop != nil }

    func start(handler: any InputRecoveryHandling) {
        guard loop == nil else { return }
        self.handler = handler
        observer.onEvent = { [weak self] event in self?.receive(event) }
        observer.start()
        loop = Task { [weak self] in
            while let interval = self?.nextInterval {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                self?.handler?.recoverInput()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        pendingRestart?.cancel()
        pendingRestart = nil
        observer.stop()
        observer.onEvent = nil
    }

    private var nextInterval: Duration? {
        guard let handler else { return nil }
        return handler.inputRecoveryIsUrgent ? timing.urgentInterval : timing.healthCheckInterval
    }

    private func receive(_ event: SystemInputLifecycleEvent) {
        switch event {
        case .willSleep:
            pendingRestart?.cancel()
            pendingRestart = nil
            handler?.suspendInputForSystemSleep()
        case .didWake, .trackpadChanged:
            pendingRestart?.cancel()
            pendingRestart = Task { [weak self] in
                guard let delay = self?.timing.restartDelay else { return }
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                self?.pendingRestart = nil
                self?.handler?.restartMultitouchInput()
            }
        case .applicationActivated:
            handler?.recoverInput()
        }
    }
}
