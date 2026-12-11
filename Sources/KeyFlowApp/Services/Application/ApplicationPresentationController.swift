import AppKit

@MainActor
protocol ApplicationPresentationControlling: AnyObject {
    var isHiddenFromDock: Bool { get }
    func prepareHiddenFromDock(_ hidden: Bool)
    func relaunch() throws
}

/// The launch-time mirror of `ApplicationPreferences.hideFromDock`. The
/// configuration is the source of truth; the mirror exists only because the
/// activation policy must be chosen before the configuration loads. It is
/// written after a configuration containing the choice is saved, and resynced
/// whenever a configuration loads.
enum ApplicationPresentationDefaults {
    static let hideFromDockKey = "application.hideFromDock"

    static var shouldHideFromDockAtLaunch: Bool {
        UserDefaults.standard.bool(forKey: hideFromDockKey)
    }
}

@MainActor
final class SystemApplicationPresentationController: ApplicationPresentationControlling {
    var isHiddenFromDock: Bool {
        NSApp.activationPolicy() == .accessory
    }

    func prepareHiddenFromDock(_ hidden: Bool) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: ApplicationPresentationDefaults.hideFromDockKey) as? Bool != hidden else {
            return
        }
        defaults.set(hidden, forKey: ApplicationPresentationDefaults.hideFromDockKey)
    }

    /// Starts the new instance only after this process has exited (waiting at
    /// most 20 s), so two instances never run input taps or write the
    /// configuration at once. Without `-n`, `open` activates this instance
    /// instead of starting a second one if it is somehow still running.
    func relaunch() throws {
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = [
            "-c", Self.relaunchScript, "keyflow-relaunch",
            String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path,
        ]
        try launcher.run()
        NSApp.terminate(nil)
    }

    static let relaunchScript =
        "i=0; while kill -0 \"$1\" 2>/dev/null && [ \"$i\" -lt 200 ]; do sleep 0.1; i=$((i + 1)); done; "
        + "exec /usr/bin/open \"$2\""
}
