import Foundation

extension AppRuntimeController {
    /// Applies the frontmost app to keyboard rules, and pauses gestures too
    /// while KeyFlow is suspended in that app.
    func setFrontmostApplication(_ bundleIdentifier: String?) {
        let suspended = keyboardEngine.setFrontmostApplication(bundleIdentifier)
        if suspended {
            gestureInputRouter.cancelActiveRoute()
            cancelActiveContinuousGestures()
        }
        gestureMonitor.setPaused(paused || suspended)
    }
}
