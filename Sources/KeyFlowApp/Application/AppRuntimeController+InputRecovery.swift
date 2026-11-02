import Foundation

/// How a recovery pass treats the keyboard event tap.
enum KeyboardTapRecovery: Equatable, Sendable {
    /// Leave the tap as it is; it is waiting for a permission that has not changed.
    case none
    /// Start the tap if it is not running. A running tap is left alone.
    case startIfStopped
    /// Recreate the tap because a permission it depends on was revoked.
    case restart
}

@MainActor
protocol InputRecoveryControlling: AnyObject {
    /// Restarts input that stopped while KeyFlow runs without its main window: the
    /// keyboard tap as requested (or when macOS keeps it disabled) and a multitouch
    /// provider that failed for a device reason or whose device stopped running.
    func recoverInput(keyboard: KeyboardTapRecovery)
    /// Ends exclusive routes and gesture lifecycles (closing the window switcher) and
    /// releases the trackpad before sleep or while the login session is inactive.
    func suspendInputForSystemSleep()
    /// Recreates the multitouch provider after wake, session activation or a trackpad
    /// change. The keyboard tap keeps running.
    func restartMultitouch()
}

extension AppRuntimeController: InputRecoveryControlling {
    func recoverInput(keyboard: KeyboardTapRecovery) {
        var keyboard = keyboard
        if keyboardEventTapHealthy, !keyboardEngine.reenableEventTapIfNeeded() {
            keyboard = .restart
        }
        switch keyboard {
        case .none:
            break
        case .startIfStopped:
            keyboardEngine.start()
        case .restart:
            keyboardEngine.stop()
            keyboardEngine.start()
        }
        gestureMonitor.provider.recoverIfNeeded()
    }

    func suspendInputForSystemSleep() {
        gestureInputRouter.cancelActiveRoute()
        cancelActiveContinuousGestures()
        gestureMonitor.provider.suspend()
    }

    func restartMultitouch() {
        guard gestureMonitor.provider.isRestartable else { return }
        gestureInputRouter.cancelActiveRoute()
        cancelActiveContinuousGestures()
        gestureMonitor.provider.restart()
    }
}
