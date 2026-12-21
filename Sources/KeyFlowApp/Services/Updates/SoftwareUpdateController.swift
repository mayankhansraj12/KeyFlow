import Combine
import Foundation
import KeyFlowCore

enum SoftwareUpdateState: Equatable, Sendable {
    /// Updates cannot work in this copy (for example a development build).
    case unavailable(String)
    case idle
    case checking
    case upToDate
    case available(UpdateManifest)
    case downloading(UpdateManifest, progress: Double)
    /// Downloaded and verified; installing is a quick swap.
    case readyToInstall(UpdateManifest)
    case installing(UpdateManifest)
    /// Installed on disk; the new version runs after a relaunch.
    case installed(UpdateManifest)
    case requiresNewerSystem(UpdateManifest)
    case failed(String)

    var manifest: UpdateManifest? {
        switch self {
        case let .available(manifest), let .downloading(manifest, _), let .readyToInstall(manifest),
            let .installing(manifest), let .installed(manifest), let .requiresNewerSystem(manifest):
            manifest
        case .unavailable, .idle, .checking, .upToDate, .failed:
            nil
        }
    }

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .installing: true
        default: false
        }
    }
}

/// Shows the update window. Scheduled checks present it without taking focus
/// from the app the user is working in.
@MainActor
protocol SoftwareUpdatePresenting: AnyObject {
    func present(activating: Bool)
}

/// Checks GitHub Releases for a signed KeyFlow update and installs it in place.
@MainActor
final class SoftwareUpdateController: ObservableObject {
    struct Timing: Sendable {
        /// Lets launch, permission checks, and input start-up finish first.
        var initialDelay: Duration = .seconds(45)
        /// How often the schedule is re-evaluated; checks run only when due.
        var pollInterval: Duration = .seconds(30 * 60)
    }

    @Published private(set) var state: SoftwareUpdateState
    @Published private(set) var mode: UpdateMode
    @Published private(set) var channel: UpdateChannel
    @Published private(set) var lastSuccessfulCheck: Date?
    @Published private(set) var skippedBuild: Int?

    let configuration: SoftwareUpdateConfiguration
    weak var presenter: (any SoftwareUpdatePresenting)?

    private let preferences: any SoftwareUpdatePreferencesStoring
    private let transport: any UpdateTransport
    private let inspector: any CodeSignatureInspecting
    private let makeInstaller: (String) -> any UpdateInstalling
    private let schedule: UpdateCheckSchedule
    private let systemVersion: SystemVersion
    private let now: () -> Date
    private let timing: Timing
    private let relaunch: @MainActor () throws -> Void
    private var verifier: UpdateManifestVerifier?
    private var installer: (any UpdateInstalling)?
    private var staged: StagedUpdate?
    private var installedManifest: UpdateManifest?
    private var schedulerTask: Task<Void, Never>?
    private var operation: Task<Void, Never>?

    init(
        configuration: SoftwareUpdateConfiguration,
        preferences: any SoftwareUpdatePreferencesStoring,
        transport: any UpdateTransport,
        inspector: any CodeSignatureInspecting,
        makeInstaller: @escaping (String) -> any UpdateInstalling,
        schedule: UpdateCheckSchedule = .standard,
        systemVersion: SystemVersion = SystemVersion(ProcessInfo.processInfo.operatingSystemVersion),
        now: @escaping () -> Date = Date.init,
        timing: Timing = Timing(),
        relaunch: @escaping @MainActor () throws -> Void
    ) {
        self.configuration = configuration
        self.preferences = preferences
        self.transport = transport
        self.inspector = inspector
        self.makeInstaller = makeInstaller
        self.schedule = schedule
        self.systemVersion = systemVersion
        self.now = now
        self.timing = timing
        self.relaunch = relaunch
        mode = preferences.mode
        channel = preferences.channel
        lastSuccessfulCheck = preferences.lastSuccessfulCheck
        skippedBuild = preferences.skippedBuild
        state = configuration.unavailableReason.map(SoftwareUpdateState.unavailable) ?? .idle
    }

    var isAvailable: Bool {
        if case .unavailable = state { return false }
        return true
    }

    /// Verifies this copy can update itself, clears leftovers from an earlier
    /// launch, and starts the schedule. Call once, after input has started.
    func start() {
        guard schedulerTask == nil, verifier == nil else { return }
        if let reason = configuration.unavailableReason {
            state = .unavailable(reason)
            return
        }
        do {
            verifier = try UpdateManifestVerifier(
                publicKeys: configuration.publicKeys,
                bundleIdentifier: configuration.bundleIdentifier
            )
            let installer = makeInstaller(try inspector.runningApplicationRequirement())
            installer.removeLeftovers()
            self.installer = installer
        } catch {
            verifier = nil
            state = .unavailable(Self.describe(error))
            KeyFlowLog.updates.notice("Software updates unavailable for this copy")
            return
        }
        state = .idle
        let timing = timing
        schedulerTask = Task { [weak self] in
            try? await Task.sleep(for: timing.initialDelay)
            while !Task.isCancelled {
                await self?.runScheduledCheckIfDue()
                try? await Task.sleep(for: timing.pollInterval)
            }
        }
    }

    func stop() {
        schedulerTask?.cancel()
        schedulerTask = nil
        operation?.cancel()
        operation = nil
    }

    /// Switching channel takes effect at the next check; nothing older is
    /// ever installed, so leaving beta keeps the current build until stable
    /// catches up.
    func setChannel(_ newChannel: UpdateChannel) {
        guard newChannel != channel else { return }
        preferences.channel = newChannel
        channel = newChannel
    }

    func setMode(_ newMode: UpdateMode) {
        guard newMode != mode else { return }
        preferences.mode = newMode
        mode = newMode
    }

    /// Check for Updates from the menu or Settings: always shows the window and
    /// ignores a skipped version.
    @discardableResult
    func checkForUpdates() -> Task<Void, Never>? {
        presenter?.present(activating: true)
        guard isAvailable, verifier != nil, !state.isBusy else { return nil }
        switch state {
        case .readyToInstall, .installed: return nil
        default: break
        }
        let task = Task { await performCheck(userInitiated: true) }
        operation = task
        return task
    }

    /// Install, or Relaunch when the update is already installed.
    @discardableResult
    func installUpdate() -> Task<Void, Never>? {
        let task: Task<Void, Never>
        switch state {
        case let .available(manifest):
            task = Task {
                if await downloadAndPrepare(manifest) { await installStaged(relaunching: true) }
            }
        case .readyToInstall:
            task = Task { await installStaged(relaunching: true) }
        case .installed:
            relaunchNow()
            return nil
        default:
            return nil
        }
        operation = task
        return task
    }

    func cancelDownload() {
        guard case let .downloading(manifest, _) = state else { return }
        operation?.cancel()
        operation = nil
        state = .available(manifest)
    }

    func skipThisVersion() {
        guard let manifest = state.manifest else { return }
        switch state {
        case .available, .readyToInstall:
            preferences.skippedBuild = manifest.build
            skippedBuild = manifest.build
            if let staged { installer?.discard(staged) }
            staged = nil
            state = .idle
        default:
            break
        }
    }

    func clearSkippedVersion() {
        preferences.skippedBuild = nil
        skippedBuild = nil
    }

    func relaunchNow() {
        do {
            try relaunch()
        } catch {
            KeyFlowLog.updates.error("Relaunch failed: \(error.localizedDescription, privacy: .private)")
            state = .failed("KeyFlow could not relaunch itself. Quit and reopen KeyFlow to finish updating.")
        }
    }

    /// One pass of the schedule: checks only when the mode allows it, nothing
    /// is in progress, and the last check is old enough.
    func runScheduledCheckIfDue() async {
        guard mode.checksAutomatically, verifier != nil, !state.isBusy else { return }
        switch state {
        case .readyToInstall, .installed, .unavailable: return
        default: break
        }
        guard
            schedule.isDue(
                lastSuccess: preferences.lastSuccessfulCheck,
                lastAttempt: preferences.lastCheckAttempt,
                now: now()
            )
        else { return }
        await performCheck(userInitiated: false)
    }

    private func performCheck(userInitiated: Bool) async {
        guard let verifier, let manifestURL = configuration.manifestURL(for: channel) else { return }
        state = .checking
        preferences.lastCheckAttempt = now()
        do {
            let data = try await transport.fetch(manifestURL, maximumBytes: UpdateManifestVerifier.maximumEnvelopeSize)
            let manifest = try verifier.verify(data)
            let checkedAt = now()
            preferences.lastSuccessfulCheck = checkedAt
            lastSuccessfulCheck = checkedAt
            let evaluator = UpdateEvaluator(
                currentBuild: max(configuration.build, installedManifest?.build ?? 0),
                systemVersion: systemVersion
            )
            switch evaluator.evaluate(manifest, skippedBuild: preferences.skippedBuild, userInitiated: userInitiated) {
            case .upToDate, .skipped:
                state = installedManifest.map(SoftwareUpdateState.installed) ?? .upToDate
            case let .requiresNewerSystem(manifest):
                state = .requiresNewerSystem(manifest)
            case let .available(manifest):
                state = .available(manifest)
                KeyFlowLog.updates.notice("Update available: build \(manifest.build, privacy: .public)")
                guard !userInitiated else { return }
                await continueScheduledUpdate(manifest)
            }
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(Self.describe(error))
            KeyFlowLog.updates.error("Update check failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func continueScheduledUpdate(_ manifest: UpdateManifest) async {
        switch mode {
        case .manual, .notify:
            presenter?.present(activating: false)
        case .downloadAndAsk:
            if await downloadAndPrepare(manifest) { presenter?.present(activating: false) }
        case .automatic:
            if await downloadAndPrepare(manifest) { await installStaged(relaunching: false) }
        }
    }

    private func downloadAndPrepare(_ manifest: UpdateManifest) async -> Bool {
        guard let installer else { return false }
        state = .downloading(manifest, progress: 0)
        do {
            let archive = try installer.downloadsDirectory().appendingPathComponent("KeyFlow-\(manifest.build).zip")
            try? FileManager.default.removeItem(at: archive)
            defer { try? FileManager.default.removeItem(at: archive) }
            try await transport.download(
                manifest.archive.url,
                expectedBytes: manifest.archive.size,
                to: archive
            ) { [weak self] fraction in
                Task { @MainActor in self?.downloadProgressed(fraction, build: manifest.build) }
            }
            try Task.checkCancellation()
            let prepared = try await Self.performFileWork {
                try installer.prepare(archiveAt: archive, manifest: manifest)
            }
            if let staged { installer.discard(staged) }
            staged = prepared
            state = .readyToInstall(manifest)
            return true
        } catch is CancellationError {
            if case .downloading = state { state = .available(manifest) }
            return false
        } catch {
            state = .failed(Self.describe(error))
            KeyFlowLog.updates.error("Update download failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private func downloadProgressed(_ fraction: Double, build: Int) {
        guard case let .downloading(manifest, _) = state, manifest.build == build else { return }
        state = .downloading(manifest, progress: min(max(fraction, 0), 1))
    }

    private func installStaged(relaunching: Bool) async {
        guard let installer, let staged else { return }
        state = .installing(staged.manifest)
        do {
            try await Self.performFileWork { try installer.install(staged) }
            self.staged = nil
            installedManifest = staged.manifest
            state = .installed(staged.manifest)
            KeyFlowLog.updates.notice("Installed build \(staged.manifest.build, privacy: .public)")
            if relaunching { relaunchNow() }
        } catch {
            installer.discard(staged)
            self.staged = nil
            state = .failed(Self.describe(error))
            KeyFlowLog.updates.error("Update install failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Checksums, `ditto`, code-signature checks, and the bundle swap block
    /// while they run, so they use their own queue rather than a Swift
    /// concurrency thread that input and UI work may be waiting for.
    private static let fileWorkQueue = DispatchQueue(label: "app.keyflow.updates.files", qos: .utility)

    private static func performFileWork<Value: Sendable>(
        _ work: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            fileWorkQueue.async { continuation.resume(with: Result { try work() }) }
        }
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case let error as UpdateManifestError: error.userFacingDescription
        case let error as UpdateTransportError: error.userFacingDescription
        case let error as UpdateInstallError: error.userFacingDescription
        case let error as CodeSignatureError: error.userFacingDescription
        default: error.localizedDescription
        }
    }
}

extension SoftwareUpdateController {
    /// The production updater for the running app.
    static func system(relaunch: @escaping @MainActor () throws -> Void) -> SoftwareUpdateController {
        let configuration = SoftwareUpdateConfiguration.current()
        let inspector = SecurityCodeSignatureInspector()
        return SoftwareUpdateController(
            configuration: configuration,
            preferences: UserDefaultsSoftwareUpdatePreferences(),
            transport: URLSessionUpdateTransport(applicationVersion: configuration.version),
            inspector: inspector,
            makeInstaller: { requirement in
                UpdateInstaller(
                    destination: configuration.bundleURL,
                    bundleIdentifier: configuration.bundleIdentifier,
                    requirement: requirement,
                    inspector: inspector,
                    workingDirectory: UpdateInstaller.defaultWorkingDirectory()
                )
            },
            relaunch: relaunch
        )
    }

    /// An updater that never checks, for tests and copies without a bundle.
    static func unavailable(_ reason: String) -> SoftwareUpdateController {
        SoftwareUpdateController(
            configuration: SoftwareUpdateConfiguration(
                bundleIdentifier: "app.keyflow.desktop",
                version: "0",
                build: 0,
                bundleURL: URL(fileURLWithPath: "/"),
                manifestURL: nil,
                publicKeys: [],
                unavailableReason: reason
            ),
            preferences: EphemeralSoftwareUpdatePreferences(),
            transport: URLSessionUpdateTransport(applicationVersion: "0"),
            inspector: SecurityCodeSignatureInspector(),
            makeInstaller: { _ in UnavailableUpdateInstaller() },
            relaunch: {}
        )
    }
}

private struct UnavailableUpdateInstaller: UpdateInstalling {
    func prepare(archiveAt archive: URL, manifest: UpdateManifest) throws -> StagedUpdate {
        throw UpdateInstallError.missingApplication
    }
    func install(_ update: StagedUpdate) throws { throw UpdateInstallError.missingApplication }
    func discard(_ update: StagedUpdate) {}
    func downloadsDirectory() throws -> URL { throw UpdateInstallError.missingApplication }
    func removeLeftovers() {}
}
