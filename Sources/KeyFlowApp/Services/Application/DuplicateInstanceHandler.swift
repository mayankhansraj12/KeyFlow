import AppKit

/// What a second KeyFlow process does instead of starting its input engines.
@MainActor
protocol DuplicateInstanceHandling: AnyObject {
    /// Called once, before any input engine starts, when another process holds
    /// the single-instance lock. `processIdentifier` is the holder's, if known.
    func handleDuplicateLaunch(heldBy processIdentifier: pid_t?)
}

/// Tells the user that KeyFlow is already running, brings the running copy
/// forward when it is the same application, and quits this copy.
@MainActor
final class SystemDuplicateInstanceHandler: DuplicateInstanceHandling {
    func handleDuplicateLaunch(heldBy processIdentifier: pid_t?) {
        KeyFlowLog.application.notice("Another KeyFlow process is running; this copy will quit")
        let runningCopy = Self.runningCopy(heldBy: processIdentifier)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "KeyFlow Is Already Running"
        alert.informativeText = Self.explanation(runningCopyIsKnown: runningCopy != nil)
        alert.addButton(withTitle: runningCopy == nil ? "Quit" : "Show KeyFlow")
        NSApp.activate()
        alert.runModal()
        runningCopy?.activate(from: .current, options: [.activateAllWindows])
        NSApp.terminate(nil)
    }

    static func explanation(runningCopyIsKnown: Bool) -> String {
        if runningCopyIsKnown {
            return "Only one copy of KeyFlow can run at a time, so this copy will quit. "
                + "The running copy stays in the menu bar."
        }
        return "Only one copy of KeyFlow can run at a time, so this copy will quit. "
            + "Another copy, such as a development build, is already running; quit it first to use this one."
    }

    /// The running application holding the lock, but only when it is KeyFlow
    /// with this copy's bundle identifier.
    static func runningCopy(
        heldBy processIdentifier: pid_t?,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> NSRunningApplication? {
        guard let bundleIdentifier else { return nil }
        let current = ProcessInfo.processInfo.processIdentifier
        if let processIdentifier {
            guard processIdentifier != current,
                let application = NSRunningApplication(processIdentifier: processIdentifier),
                application.bundleIdentifier == bundleIdentifier
            else { return nil }
            return application
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .first { $0.processIdentifier != current }
    }
}
