/// What KeyFlow remembers between launches to decide whether to start paused.
public struct LaunchHealthLedger: Codable, Equatable, Sendable {
    /// Launches in a row that ended without KeyFlow running healthily.
    public var consecutiveUnhealthyLaunches: Int
    /// True from launch until KeyFlow runs healthily or quits normally.
    public var launchInProgress: Bool

    public init(consecutiveUnhealthyLaunches: Int = 0, launchInProgress: Bool = false) {
        self.consecutiveUnhealthyLaunches = consecutiveUnhealthyLaunches
        self.launchInProgress = launchInProgress
    }
}

/// Starts KeyFlow paused after two launches in a row that crashed or hung
/// before its input engines ran for ten seconds, so a bad state can't trap
/// the user in a loop of stuck input.
public enum SafeStartPolicy {
    public static let unhealthyLaunchLimit = 2
    public static let healthySeconds: Double = 10

    /// Called at launch. A launch still marked in progress never finished.
    public static func beginLaunch(_ ledger: LaunchHealthLedger) -> (ledger: LaunchHealthLedger, startPaused: Bool) {
        var next = ledger
        if ledger.launchInProgress {
            next.consecutiveUnhealthyLaunches = min(ledger.consecutiveUnhealthyLaunches + 1, 100)
        }
        next.launchInProgress = true
        return (next, next.consecutiveUnhealthyLaunches >= unhealthyLaunchLimit)
    }

    /// Called once KeyFlow has run healthily for `healthySeconds`.
    public static func markHealthy(_: LaunchHealthLedger) -> LaunchHealthLedger {
        LaunchHealthLedger()
    }

    /// Called on a normal quit: the launch ended, but proved nothing either way.
    public static func markQuit(_ ledger: LaunchHealthLedger) -> LaunchHealthLedger {
        var next = ledger
        next.launchInProgress = false
        return next
    }
}
