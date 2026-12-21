import Foundation
import KeyFlowCore

/// What the running copy knows about itself and where its updates come from,
/// read from its Info.plist.
struct SoftwareUpdateConfiguration: Equatable, Sendable {
    static let manifestURLKey = "KeyFlowUpdateManifestURL"
    static let betaManifestURLKey = "KeyFlowUpdateBetaManifestURL"
    static let publicKeysKey = "KeyFlowUpdatePublicKeys"
    static let disableEnvironmentKey = "KEYFLOW_DISABLE_UPDATES"

    let bundleIdentifier: String
    let version: String
    let build: Int
    let bundleURL: URL
    let manifestURL: URL?
    /// The beta feed; without one, the beta channel reads the stable feed.
    let betaManifestURL: URL?
    let publicKeys: [String]
    /// Why updates cannot work in this copy, or nil when they can.
    let unavailableReason: String?

    init(
        bundleIdentifier: String,
        version: String,
        build: Int,
        bundleURL: URL,
        manifestURL: URL?,
        betaManifestURL: URL? = nil,
        publicKeys: [String],
        unavailableReason: String? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.build = build
        self.bundleURL = bundleURL
        self.manifestURL = manifestURL
        self.betaManifestURL = betaManifestURL.flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
        self.publicKeys = publicKeys
        self.unavailableReason =
            unavailableReason
            ?? Self.reason(bundleURL: bundleURL, manifestURL: manifestURL, publicKeys: publicKeys, build: build)
    }

    static func current(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> SoftwareUpdateConfiguration {
        let info = bundle.infoDictionary ?? [:]
        let manifest = (info[manifestURLKey] as? String).flatMap(URL.init(string:))
        let betaManifest = (info[betaManifestURLKey] as? String).flatMap(URL.init(string:))
        let keys = (info[publicKeysKey] as? [String]) ?? []
        let disabled =
            environment[disableEnvironmentKey] == "1"
            ? "Update checks are turned off for this launch (\(disableEnvironmentKey)=1)." : nil
        return SoftwareUpdateConfiguration(
            bundleIdentifier: bundle.bundleIdentifier ?? "",
            version: info["CFBundleShortVersionString"] as? String ?? "0",
            build: Int(info["CFBundleVersion"] as? String ?? "") ?? 0,
            bundleURL: bundle.bundleURL,
            manifestURL: manifest,
            betaManifestURL: betaManifest,
            publicKeys: keys,
            unavailableReason: disabled
        )
    }

    func manifestURL(for channel: UpdateChannel) -> URL? {
        switch channel {
        case .stable: manifestURL
        case .beta: betaManifestURL ?? manifestURL
        }
    }

    private static func reason(bundleURL: URL, manifestURL: URL?, publicKeys: [String], build: Int) -> String? {
        guard bundleURL.pathExtension == "app" else {
            return "Software updates are available only in the packaged KeyFlow app."
        }
        guard build > 0 else { return "This build has no build number, so updates cannot be compared." }
        guard let manifestURL, manifestURL.scheme?.lowercased() == "https" else {
            return "This build has no secure update location configured."
        }
        guard publicKeys.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return "This build has no update-signing key, so it cannot verify updates."
        }
        return nil
    }
}

/// The updater's own small state: the user's chosen mode, when it last
/// checked, and a version the user chose to skip.
@MainActor
protocol SoftwareUpdatePreferencesStoring: AnyObject {
    var mode: UpdateMode { get set }
    var lastSuccessfulCheck: Date? { get set }
    var lastCheckAttempt: Date? { get set }
    var skippedBuild: Int? { get set }
    var channel: UpdateChannel { get set }
}

@MainActor
final class UserDefaultsSoftwareUpdatePreferences: SoftwareUpdatePreferencesStoring {
    private enum Key {
        static let mode = "updates.mode"
        static let lastSuccessfulCheck = "updates.lastSuccessfulCheck"
        static let lastCheckAttempt = "updates.lastCheckAttempt"
        static let skippedBuild = "updates.skippedBuild"
        static let channel = "updates.channel"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var mode: UpdateMode {
        get { defaults.string(forKey: Key.mode).flatMap(UpdateMode.init(rawValue:)) ?? .default }
        set { defaults.set(newValue.rawValue, forKey: Key.mode) }
    }

    var lastSuccessfulCheck: Date? {
        get { defaults.object(forKey: Key.lastSuccessfulCheck) as? Date }
        set { defaults.set(newValue, forKey: Key.lastSuccessfulCheck) }
    }

    var lastCheckAttempt: Date? {
        get { defaults.object(forKey: Key.lastCheckAttempt) as? Date }
        set { defaults.set(newValue, forKey: Key.lastCheckAttempt) }
    }

    var skippedBuild: Int? {
        get { defaults.object(forKey: Key.skippedBuild) as? Int }
        set { defaults.set(newValue, forKey: Key.skippedBuild) }
    }

    var channel: UpdateChannel {
        get { defaults.string(forKey: Key.channel).flatMap(UpdateChannel.init(rawValue:)) ?? .stable }
        set { defaults.set(newValue.rawValue, forKey: Key.channel) }
    }
}

/// Preferences that live only in memory, for an updater that never persists.
@MainActor
final class EphemeralSoftwareUpdatePreferences: SoftwareUpdatePreferencesStoring {
    var mode: UpdateMode = .default
    var lastSuccessfulCheck: Date?
    var lastCheckAttempt: Date?
    var skippedBuild: Int?
    var channel: UpdateChannel = .stable
}
