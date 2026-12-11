import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Software update configuration and presentation", .serialized)
struct SoftwareUpdateConfigurationTests {
    private let signing = UpdateSigningFixture()

    /// Writes a bundle with `info` to a temporary folder and loads it.
    private func bundle(named name: String, info: [String: Any]) throws -> (Bundle, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyFlowUpdateConfiguration-\(UUID().uuidString)", isDirectory: true)
        let url = root.appendingPathComponent(name, isDirectory: true)
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return (try #require(Bundle(url: url)), root)
    }

    private var releaseInfo: [String: Any] {
        [
            "CFBundleIdentifier": "app.keyflow.desktop",
            "CFBundleShortVersionString": "0.2.0",
            "CFBundleVersion": "9",
            SoftwareUpdateConfiguration.manifestURLKey:
                "https://github.com/mayankhansraj12/KeyFlow/releases/latest/download/KeyFlow-update.json",
            SoftwareUpdateConfiguration.publicKeysKey: [signing.publicKey],
        ]
    }

    @Test("A packaged release reads its version, feed, and trusted keys from Info.plist")
    func packagedReleaseIsConfigured() throws {
        let (bundle, root) = try bundle(named: "KeyFlow.app", info: releaseInfo)
        defer { try? FileManager.default.removeItem(at: root) }
        let configuration = SoftwareUpdateConfiguration.current(bundle: bundle, environment: [:])
        #expect(configuration.unavailableReason == nil)
        #expect(configuration.version == "0.2.0")
        #expect(configuration.build == 9)
        #expect(configuration.publicKeys == [signing.publicKey])
        #expect(configuration.manifestURL?.lastPathComponent == "KeyFlow-update.json")
    }

    @Test("Development copies, missing keys, insecure feeds, and the opt-out disable updates")
    func unavailableCopies() throws {
        let (app, appRoot) = try bundle(named: "KeyFlow.app", info: releaseInfo)
        defer { try? FileManager.default.removeItem(at: appRoot) }
        let optedOut = SoftwareUpdateConfiguration.current(
            bundle: app,
            environment: [SoftwareUpdateConfiguration.disableEnvironmentKey: "1"]
        )
        #expect(optedOut.unavailableReason?.contains("KEYFLOW_DISABLE_UPDATES") == true)

        let (tool, toolRoot) = try bundle(named: "KeyFlowApp.xctest", info: releaseInfo)
        defer { try? FileManager.default.removeItem(at: toolRoot) }
        #expect(SoftwareUpdateConfiguration.current(bundle: tool, environment: [:]).unavailableReason != nil)

        var info = releaseInfo
        info[SoftwareUpdateConfiguration.publicKeysKey] = [String]()
        let (unsigned, unsignedRoot) = try bundle(named: "KeyFlow.app", info: info)
        defer { try? FileManager.default.removeItem(at: unsignedRoot) }
        let noKeys = SoftwareUpdateConfiguration.current(bundle: unsigned, environment: [:])
        #expect(noKeys.unavailableReason?.contains("update-signing key") == true)

        info = releaseInfo
        info[SoftwareUpdateConfiguration.manifestURLKey] = "http://example.com/KeyFlow-update.json"
        let (insecure, insecureRoot) = try bundle(named: "KeyFlow.app", info: info)
        defer { try? FileManager.default.removeItem(at: insecureRoot) }
        #expect(SoftwareUpdateConfiguration.current(bundle: insecure, environment: [:]).unavailableReason != nil)

        info = releaseInfo
        info["CFBundleVersion"] = "dev"
        let (unnumbered, unnumberedRoot) = try bundle(named: "KeyFlow.app", info: info)
        defer { try? FileManager.default.removeItem(at: unnumberedRoot) }
        #expect(SoftwareUpdateConfiguration.current(bundle: unnumbered, environment: [:]).unavailableReason != nil)
    }

    @Test("Preferences persist in the app's own defaults")
    func preferencesPersist() throws {
        let suite = "app.keyflow.tests.updates.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = UserDefaultsSoftwareUpdatePreferences(defaults: defaults)
        #expect(preferences.mode == .notify)
        #expect(preferences.lastSuccessfulCheck == nil)
        let checked = Date(timeIntervalSince1970: 1_800_000_000)
        preferences.mode = .automatic
        preferences.lastSuccessfulCheck = checked
        preferences.lastCheckAttempt = checked
        preferences.skippedBuild = 12

        let reloaded = UserDefaultsSoftwareUpdatePreferences(defaults: defaults)
        #expect(reloaded.mode == .automatic)
        #expect(reloaded.lastSuccessfulCheck == checked)
        #expect(reloaded.lastCheckAttempt == checked)
        #expect(reloaded.skippedBuild == 12)
        reloaded.skippedBuild = nil
        #expect(UserDefaultsSoftwareUpdatePreferences(defaults: defaults).skippedBuild == nil)
    }

    @Test("The transport refuses anything but HTTPS before making a request")
    func transportRequiresHTTPS() async throws {
        let transport = URLSessionUpdateTransport(applicationVersion: "0.2.0")
        let insecure = try #require(URL(string: "http://github.com/KeyFlow-update.json"))
        await #expect(throws: UpdateTransportError.insecureURL) {
            _ = try await transport.fetch(insecure, maximumBytes: 1_024)
        }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: destination) }
        await #expect(throws: UpdateTransportError.insecureURL) {
            try await transport.download(insecure, expectedBytes: 4, to: destination) { _ in }
        }
    }

    @Test("Every state has a title and message, and the menu offers only actionable updates")
    func presentation() {
        let manifest = signing.manifest(build: 10)
        let states: [SoftwareUpdateState] = [
            .unavailable("Not packaged."), .idle, .checking, .upToDate, .available(manifest),
            .downloading(manifest, progress: 0.42), .readyToInstall(manifest), .installing(manifest),
            .installed(manifest), .requiresNewerSystem(manifest), .failed("Offline."),
        ]
        for state in states {
            let presentation = SoftwareUpdatePresentation(state: state, installedVersion: "0.2.0")
            #expect(!presentation.title.isEmpty)
            #expect(!presentation.message.isEmpty)
            #expect(!presentation.systemImage.isEmpty)
        }
        #expect(
            SoftwareUpdatePresentation(state: .downloading(manifest, progress: 0.42), installedVersion: "0.2.0")
                .message.hasPrefix("42%")
        )
        #expect(SoftwareUpdatePresentation.menuItemTitle(for: .available(manifest))?.contains("0.3.0") == true)
        #expect(SoftwareUpdatePresentation.menuItemTitle(for: .installed(manifest))?.hasPrefix("Relaunch") == true)
        #expect(SoftwareUpdatePresentation.menuItemTitle(for: .upToDate) == nil)
        #expect(SoftwareUpdatePresentation.releaseNotes(for: .available(manifest)) != nil)
        #expect(SoftwareUpdatePresentation.releaseNotes(for: .requiresNewerSystem(manifest)) == nil)
        #expect(SoftwareUpdatePresentation.releaseNotes(for: .upToDate) == nil)
        #expect(SoftwareUpdatePresentation.lastCheckedDescription(nil) == "Never")
        #expect(SoftwareUpdateState.checking.isBusy)
        #expect(!SoftwareUpdateState.available(manifest).isBusy)
        #expect(SoftwareUpdateState.failed("x").manifest == nil)
    }

    @Test("The test-only updater is unavailable and never schedules work")
    func unavailableFactory() {
        let controller = SoftwareUpdateController.unavailable("Tests.")
        controller.start()
        #expect(controller.state == .unavailable("Tests."))
        controller.stop()
        #expect(!controller.isAvailable)
    }
}
