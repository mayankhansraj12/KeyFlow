import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("In-app software update")
struct SoftwareUpdateControllerTests {
    private let signing = UpdateSigningFixture()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Harness {
        let controller: SoftwareUpdateController
        let transport: FakeUpdateTransport
        let installer: FakeUpdateInstaller
        let preferences: EphemeralSoftwareUpdatePreferences
        let presenter: RecordingUpdatePresenter
        let relaunches: Counter
    }

    @MainActor
    final class Counter {
        var value = 0
    }

    private func harness(
        manifest: UpdateManifest? = nil,
        response: Result<Data, any Error>? = nil,
        mode: UpdateMode = .notify,
        configuration: SoftwareUpdateConfiguration? = nil,
        inspector: FakeCodeSignatureInspector = FakeCodeSignatureInspector(),
        systemVersion: SystemVersion = SystemVersion(major: 15)
    ) throws -> Harness {
        let result = try response ?? .success(signing.signed(manifest ?? signing.manifest()))
        let transport = FakeUpdateTransport(manifest: result)
        let installer = FakeUpdateInstaller()
        let preferences = EphemeralSoftwareUpdatePreferences()
        preferences.mode = mode
        let presenter = RecordingUpdatePresenter()
        let relaunches = Counter()
        let controller = SoftwareUpdateController(
            configuration: configuration ?? signing.configuration(),
            preferences: preferences,
            transport: transport,
            inspector: inspector,
            makeInstaller: { _ in installer },
            systemVersion: systemVersion,
            now: { [now] in now },
            timing: .init(initialDelay: .seconds(3_600), pollInterval: .seconds(3_600)),
            relaunch: { relaunches.value += 1 }
        )
        controller.presenter = presenter
        controller.start()
        return Harness(
            controller: controller,
            transport: transport,
            installer: installer,
            preferences: preferences,
            presenter: presenter,
            relaunches: relaunches
        )
    }

    @Test("A copy that cannot update itself never contacts the network")
    func unavailableCopyStaysOffline() async throws {
        let unpackaged = try harness(configuration: signing.configuration(reason: "Not packaged."))
        #expect(unpackaged.controller.state == .unavailable("Not packaged."))
        #expect(!unpackaged.controller.isAvailable)
        #expect(unpackaged.controller.checkForUpdates() == nil)
        await unpackaged.controller.runScheduledCheckIfDue()
        #expect(unpackaged.transport.fetchCount == 0)
        #expect(unpackaged.presenter.presentations == [true])

        let adHoc = try harness(inspector: .init(requirement: .failure(.runningCopyNotCertificateSigned)))
        #expect(
            adHoc.controller.state
                == .unavailable(CodeSignatureError.runningCopyNotCertificateSigned.userFacingDescription))
        await adHoc.controller.runScheduledCheckIfDue()
        #expect(adHoc.transport.fetchCount == 0)
        #expect(adHoc.installer.leftoversRemoved == 0)
        unpackaged.installer.cleanUp()
        adHoc.installer.cleanUp()
    }

    @Test("Check for Updates shows a newer release without downloading it")
    func manualCheckFindsUpdate() async throws {
        let newer = signing.manifest(build: 10)
        let h = try harness(manifest: newer)
        defer { h.installer.cleanUp() }
        #expect(h.installer.leftoversRemoved == 1)
        await h.controller.checkForUpdates()?.value
        #expect(h.controller.state == .available(newer))
        #expect(h.presenter.presentations == [true])
        #expect(h.transport.downloads.isEmpty)
        #expect(h.preferences.lastSuccessfulCheck == now)
        #expect(h.controller.lastSuccessfulCheck == now)
    }

    @Test("The same or an older published build reports up to date")
    func upToDate() async throws {
        let h = try harness(manifest: signing.manifest(build: 9))
        defer { h.installer.cleanUp() }
        await h.controller.checkForUpdates()?.value
        #expect(h.controller.state == .upToDate)
    }

    @Test("A scheduled check in the default mode asks without taking focus, and only when due")
    func scheduledNotify() async throws {
        let newer = signing.manifest(build: 10)
        let h = try harness(manifest: newer)
        defer { h.installer.cleanUp() }
        await h.controller.runScheduledCheckIfDue()
        #expect(h.controller.state == .available(newer))
        #expect(h.presenter.presentations == [false])
        #expect(h.transport.downloads.isEmpty)

        // Checked moments ago: the next pass does not contact GitHub again.
        await h.controller.runScheduledCheckIfDue()
        #expect(h.transport.fetchCount == 1)
    }

    @Test("Manual mode never checks on a schedule")
    func manualModeSkipsSchedule() async throws {
        let h = try harness(mode: .manual)
        defer { h.installer.cleanUp() }
        await h.controller.runScheduledCheckIfDue()
        #expect(h.transport.fetchCount == 0)
        h.controller.setMode(.notify)
        #expect(h.preferences.mode == .notify)
        #expect(h.controller.mode == .notify)
        await h.controller.runScheduledCheckIfDue()
        #expect(h.transport.fetchCount == 1)
    }

    @Test("Download-and-ask prepares the update, then asks to relaunch")
    func downloadAndAsk() async throws {
        let newer = signing.manifest(build: 10)
        let h = try harness(manifest: newer, mode: .downloadAndAsk)
        defer { h.installer.cleanUp() }
        await h.controller.runScheduledCheckIfDue()
        #expect(h.controller.state == .readyToInstall(newer))
        #expect(h.installer.prepared == [10])
        #expect(h.installer.installed.isEmpty)
        #expect(h.presenter.presentations == [false])

        await h.controller.installUpdate()?.value
        #expect(h.installer.installed == [10])
        #expect(h.controller.state == .installed(newer))
        #expect(h.relaunches.value == 1)
    }

    @Test("Automatic mode installs quietly; the new version starts at the next launch")
    func automaticInstall() async throws {
        let newer = signing.manifest(build: 10)
        let h = try harness(manifest: newer, mode: .automatic)
        defer { h.installer.cleanUp() }
        await h.controller.runScheduledCheckIfDue()
        #expect(h.installer.installed == [10])
        #expect(h.controller.state == .installed(newer))
        #expect(h.relaunches.value == 0)
        #expect(h.presenter.presentations.isEmpty)

        // Installed and waiting for a relaunch: no further checks or installs.
        await h.controller.runScheduledCheckIfDue()
        #expect(h.transport.fetchCount == 1)
        h.controller.installUpdate()
        #expect(h.relaunches.value == 1)
    }

    @Test("Install and Relaunch downloads, verifies, installs, and relaunches")
    func installFromAvailable() async throws {
        let newer = signing.manifest(build: 10)
        let h = try harness(manifest: newer)
        defer { h.installer.cleanUp() }
        await h.controller.checkForUpdates()?.value
        await h.controller.installUpdate()?.value
        #expect(h.transport.downloads == [newer.archive.url])
        #expect(h.installer.prepared == [10])
        #expect(h.installer.installed == [10])
        #expect(h.relaunches.value == 1)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: h.installer.directory.path)
        #expect(!leftovers.contains("KeyFlow-10.zip"))
    }

    @Test("Network, signature, verification, and install failures leave the app unchanged")
    func failuresAreReported() async throws {
        let offline = try harness(response: .failure(UpdateTransportError.offline))
        await offline.controller.checkForUpdates()?.value
        #expect(offline.controller.state == .failed(UpdateTransportError.offline.userFacingDescription))
        #expect(offline.preferences.lastCheckAttempt == now)
        #expect(offline.preferences.lastSuccessfulCheck == nil)
        offline.installer.cleanUp()

        let forged = try UpdateSigningFixture().signed(signing.manifest(build: 10))
        let untrusted = try harness(response: .success(forged))
        await untrusted.controller.checkForUpdates()?.value
        #expect(untrusted.controller.state == .failed(UpdateManifestError.untrustedSignature.userFacingDescription))
        untrusted.installer.cleanUp()

        let rejected = try harness()
        rejected.installer.prepareError = UpdateInstallError.checksumMismatch
        await rejected.controller.checkForUpdates()?.value
        await rejected.controller.installUpdate()?.value
        #expect(rejected.controller.state == .failed(UpdateInstallError.checksumMismatch.userFacingDescription))
        #expect(rejected.installer.installed.isEmpty)
        #expect(rejected.relaunches.value == 0)
        rejected.installer.cleanUp()

        let readOnly = try harness()
        readOnly.installer.installError = UpdateInstallError.destinationNotWritable("/Applications")
        await readOnly.controller.checkForUpdates()?.value
        await readOnly.controller.installUpdate()?.value
        #expect(readOnly.installer.discarded == [10])
        #expect(readOnly.relaunches.value == 0)
        #expect(
            readOnly.controller.state
                == .failed(UpdateInstallError.destinationNotWritable("/Applications").userFacingDescription)
        )
        readOnly.installer.cleanUp()
    }

    @Test("Skip This Version hides that build from scheduled checks only")
    func skipVersion() async throws {
        let newer = signing.manifest(build: 10)
        let h = try harness(manifest: newer)
        defer { h.installer.cleanUp() }
        await h.controller.checkForUpdates()?.value
        h.controller.skipThisVersion()
        #expect(h.preferences.skippedBuild == 10)
        #expect(h.controller.skippedBuild == 10)
        #expect(h.controller.state == .idle)

        h.preferences.lastSuccessfulCheck = nil
        h.preferences.lastCheckAttempt = nil
        await h.controller.runScheduledCheckIfDue()
        #expect(h.controller.state == .upToDate)
        await h.controller.checkForUpdates()?.value
        #expect(h.controller.state == .available(newer))

        h.controller.clearSkippedVersion()
        #expect(h.preferences.skippedBuild == nil)
        #expect(h.controller.skippedBuild == nil)
    }

    @Test("A release for a newer macOS is shown but cannot be installed")
    func newerSystemRequired() async throws {
        let future = signing.manifest(build: 10, minimumSystemVersion: "30.0")
        let h = try harness(manifest: future)
        defer { h.installer.cleanUp() }
        await h.controller.checkForUpdates()?.value
        #expect(h.controller.state == .requiresNewerSystem(future))
        #expect(h.controller.installUpdate() == nil)
    }

    @Test("Cancelling a download returns to the offered update")
    func cancelDownload() async throws {
        let newer = signing.manifest(build: 10)
        let h = try harness(manifest: newer)
        defer { h.installer.cleanUp() }
        h.transport.downloadDelay = .seconds(30)
        await h.controller.checkForUpdates()?.value
        let install = h.controller.installUpdate()
        for _ in 0..<200 {
            if case .downloading = h.controller.state { break }
            await Task.yield()
        }
        guard case .downloading = h.controller.state else {
            Issue.record("the download never started")
            return
        }
        h.controller.cancelDownload()
        await install?.value
        #expect(h.controller.state == .available(newer))
        #expect(h.installer.prepared.isEmpty)
    }

    @Test("A failed relaunch explains how to finish the update")
    func relaunchFailure() throws {
        struct RelaunchFailed: Error {}
        let controller = SoftwareUpdateController(
            configuration: signing.configuration(),
            preferences: EphemeralSoftwareUpdatePreferences(),
            transport: FakeUpdateTransport(manifest: .failure(UpdateTransportError.offline)),
            inspector: FakeCodeSignatureInspector(),
            makeInstaller: { _ in FakeUpdateInstaller() },
            relaunch: { throw RelaunchFailed() }
        )
        controller.relaunchNow()
        guard case let .failed(message) = controller.state else {
            Issue.record("expected a failure state")
            return
        }
        #expect(message.contains("Quit and reopen"))
    }

    @Test("Every updater error has a user-facing explanation")
    func errorDescriptions() {
        let errors: [any Error] = [
            UpdateTransportError.insecureURL, UpdateTransportError.httpStatus(404),
            UpdateTransportError.httpStatus(500), UpdateTransportError.tooLarge,
            UpdateTransportError.sizeMismatch(expected: 1, actual: 2), UpdateTransportError.offline,
            UpdateTransportError.failed("x"), UpdateInstallError.checksumMismatch,
            UpdateInstallError.extractionFailed(1), UpdateInstallError.missingApplication,
            UpdateInstallError.wrongBundle("x"), UpdateInstallError.translocated,
            UpdateInstallError.destinationNotWritable("/x"), UpdateInstallError.replacementDenied,
            UpdateInstallError.swapFailed(1),
            CodeSignatureError.runningCopyNotCertificateSigned, CodeSignatureError.unreadable(1),
            CodeSignatureError.invalid(1), UpdateManifestError.tooLarge,
        ]
        for error in errors {
            #expect(!SoftwareUpdateController.describe(error).isEmpty)
        }
        #expect(SoftwareUpdateController.describe(UpdateTransportError.httpStatus(404)).contains("404"))
    }

    @Test("The beta channel reads the beta feed, remembers the choice, and offers no older build")
    func betaChannel() async throws {
        let beta = try #require(
            URL(string: "https://github.com/mayankhansraj12/KeyFlow/releases/download/beta-feed/KeyFlow-update.json"))
        let base = signing.configuration()
        let configuration = SoftwareUpdateConfiguration(
            bundleIdentifier: base.bundleIdentifier, version: base.version, build: base.build,
            bundleURL: base.bundleURL, manifestURL: base.manifestURL, betaManifestURL: beta,
            publicKeys: base.publicKeys)
        #expect(configuration.manifestURL(for: .beta) == beta)
        #expect(configuration.manifestURL(for: .stable) == base.manifestURL)
        #expect(base.manifestURL(for: .beta) == base.manifestURL)
        let insecure = SoftwareUpdateConfiguration(
            bundleIdentifier: base.bundleIdentifier, version: base.version, build: base.build,
            bundleURL: base.bundleURL, manifestURL: base.manifestURL,
            betaManifestURL: URL(string: "http://example.com/feed.json"), publicKeys: base.publicKeys)
        #expect(insecure.betaManifestURL == nil)

        let older = try harness(manifest: signing.manifest(build: 8), configuration: configuration)
        older.controller.setChannel(.beta)
        older.controller.setChannel(.beta)
        #expect(older.preferences.channel == .beta)
        #expect(older.controller.channel == .beta)
        await older.controller.checkForUpdates()?.value
        #expect(older.transport.fetchedURLs.last == beta)
        #expect(older.installer.prepared.isEmpty)
        older.controller.setChannel(.stable)
        await older.controller.checkForUpdates()?.value
        #expect(older.transport.fetchedURLs.last == base.manifestURL)
        #expect(UpdateChannel.allCases.allSatisfy { !$0.displayName.isEmpty && !$0.detail.isEmpty })
    }

    @Test("The channel preference is stored in user defaults and defaults to stable")
    func channelPreference() throws {
        let suite = "keyflow.channel.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = UserDefaultsSoftwareUpdatePreferences(defaults: defaults)
        #expect(preferences.channel == .stable)
        preferences.channel = .beta
        #expect(UserDefaultsSoftwareUpdatePreferences(defaults: defaults).channel == .beta)
    }
}
