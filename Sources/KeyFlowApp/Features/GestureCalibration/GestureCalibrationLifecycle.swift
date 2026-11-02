import AppKit
import SwiftUI

struct GestureCalibrationTiming: Sendable {
    /// Neutral contacts finish, and stillness may lift, after this hold.
    var holdDuration: Duration = .milliseconds(650)
    /// Normal gestures return when a step waits this long without its contacts.
    var idleTimeout: Duration = .seconds(120)
    /// One deferred retry lets a closing calibration window release input first.
    var acquisitionRetryDelay: Duration = .milliseconds(150)

    static let standard = Self()
}

/// Reports system events that must end an in-progress calibration capture:
/// sleep, display sleep, screen lock, and switching to another user session.
@MainActor
final class GestureCalibrationLifecycleObserver {
    private var observations: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    init(onInterruption: @escaping @MainActor @Sendable () -> Void) {
        let workspace = NSWorkspace.shared.notificationCenter
        let workspaceEvents = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        for name in workspaceEvents {
            observe(name, in: workspace, onInterruption: onInterruption)
        }
        observe(
            Notification.Name("com.apple.screenIsLocked"),
            in: DistributedNotificationCenter.default(),
            onInterruption: onInterruption
        )
    }

    func stop() {
        for observation in observations {
            observation.center.removeObserver(observation.token)
        }
        observations.removeAll()
    }

    private func observe(
        _ name: Notification.Name,
        in center: NotificationCenter,
        onInterruption: @escaping @MainActor @Sendable () -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { onInterruption() }
        }
        observations.append((center, token))
    }
}

/// Calls `onMinimize` when the window hosting this view starts minimizing.
struct GestureCalibrationMinimizeObserver: NSViewRepresentable {
    let onMinimize: @MainActor @Sendable () -> Void

    func makeNSView(context _: Context) -> ObserverView {
        ObserverView(onMinimize: onMinimize)
    }

    func updateNSView(_ view: ObserverView, context _: Context) {
        view.onMinimize = onMinimize
    }

    final class ObserverView: NSView {
        var onMinimize: @MainActor @Sendable () -> Void
        private var token: (any NSObjectProtocol)?

        init(onMinimize: @escaping @MainActor @Sendable () -> Void) {
            self.onMinimize = onMinimize
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else { return }
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.willMiniaturizeNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.onMinimize() }
            }
        }
    }
}
