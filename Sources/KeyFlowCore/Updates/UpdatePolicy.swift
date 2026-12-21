import Foundation

/// How much the updater does on its own once a scheduled check finds a release.
/// Checking for Updates from the menu or Settings works in every mode.
public enum UpdateMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// No scheduled checks.
    case manual
    /// Check daily; show the release and install only when asked.
    case notify
    /// Check daily, download and verify in the background, then ask to relaunch.
    case downloadAndAsk
    /// Check daily, download, verify, and install; the new version starts at the
    /// next launch, or right away when the user chooses Relaunch.
    case automatic

    public static let `default` = UpdateMode.notify

    public var id: String { rawValue }

    public var checksAutomatically: Bool { self != .manual }

    public var displayName: String {
        switch self {
        case .manual: "Don't check automatically"
        case .notify: "Check daily and ask before installing"
        case .downloadAndAsk: "Download automatically, ask to relaunch"
        case .automatic: "Install updates automatically"
        }
    }

    public var detail: String {
        switch self {
        case .manual:
            "KeyFlow contacts GitHub only when you choose Check for Updates."
        case .notify:
            "Once a day KeyFlow checks GitHub for a new release and shows it to you. Nothing is downloaded until you choose Install."
        case .downloadAndAsk:
            "New releases are downloaded and verified in the background. KeyFlow asks before relaunching into the new version."
        case .automatic:
            "New releases are downloaded, verified, and installed in the background. The new version starts the next time KeyFlow launches."
        }
    }
}

/// A macOS version such as `15.0` or `15.4.1`.
public struct SystemVersion: Comparable, CustomStringConvertible, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int = 0, patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init(_ version: OperatingSystemVersion) {
        self.init(major: version.majorVersion, minor: version.minorVersion, patch: version.patchVersion)
    }

    /// Parses one to three dot-separated non-negative integers.
    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), let value = Int(part), value >= 0 else { return nil }
            numbers.append(value)
        }
        while numbers.count < 3 { numbers.append(0) }
        self.init(major: numbers[0], minor: numbers[1], patch: numbers[2])
    }

    public var description: String { patch == 0 ? "\(major).\(minor)" : "\(major).\(minor).\(patch)" }

    public static func < (lhs: SystemVersion, rhs: SystemVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

public enum UpdateAvailability: Equatable, Sendable {
    case upToDate
    case available(UpdateManifest)
    /// The user chose Skip This Version; only a manual check shows it again.
    case skipped(UpdateManifest)
    case requiresNewerSystem(UpdateManifest)
}

/// Decides what a verified manifest means for the running copy.
public struct UpdateEvaluator: Sendable {
    public let currentBuild: Int
    public let systemVersion: SystemVersion

    public init(currentBuild: Int, systemVersion: SystemVersion) {
        self.currentBuild = currentBuild
        self.systemVersion = systemVersion
    }

    /// Only a strictly higher build is an update, so an old or replayed
    /// manifest can never downgrade KeyFlow.
    public func evaluate(
        _ manifest: UpdateManifest,
        skippedBuild: Int?,
        userInitiated: Bool
    ) -> UpdateAvailability {
        guard manifest.build > currentBuild else { return .upToDate }
        if let minimum = SystemVersion(manifest.minimumSystemVersion), minimum > systemVersion {
            return .requiresNewerSystem(manifest)
        }
        if !userInitiated, skippedBuild == manifest.build { return .skipped(manifest) }
        return .available(manifest)
    }
}

/// When the next scheduled check is due: a day after the last successful one,
/// or an hour after a failed attempt.
public struct UpdateCheckSchedule: Equatable, Sendable {
    public static let standard = UpdateCheckSchedule(checkInterval: 86_400, retryInterval: 3_600)

    public let checkInterval: TimeInterval
    public let retryInterval: TimeInterval

    public init(checkInterval: TimeInterval, retryInterval: TimeInterval) {
        self.checkInterval = checkInterval
        self.retryInterval = retryInterval
    }

    public func nextCheck(lastSuccess: Date?, lastAttempt: Date?, now: Date) -> Date {
        // A date in the future means the clock moved back; check now rather
        // than wait for a time that may be far away.
        let success = lastSuccess.flatMap { $0 > now ? nil : $0 }
        let attempt = lastAttempt.flatMap { $0 > now ? nil : $0 }
        var next = success.map { $0.addingTimeInterval(checkInterval) } ?? now
        if let attempt, attempt > (success ?? .distantPast) {
            next = max(next, attempt.addingTimeInterval(retryInterval))
        }
        return next
    }

    public func isDue(lastSuccess: Date?, lastAttempt: Date?, now: Date) -> Bool {
        nextCheck(lastSuccess: lastSuccess, lastAttempt: lastAttempt, now: now) <= now
    }
}

/// Which releases the updater offers. Beta also receives stable releases as
/// soon as they're newer, and leaving beta never installs an older build.
public enum UpdateChannel: String, Codable, CaseIterable, Identifiable, Sendable {
    case stable
    case beta

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stable: "Stable"
        case .beta: "Beta"
        }
    }

    public var detail: String {
        switch self {
        case .stable: "Only finished releases."
        case .beta: "Early builds of new features, which may have rough edges. You get stable releases too."
        }
    }
}
