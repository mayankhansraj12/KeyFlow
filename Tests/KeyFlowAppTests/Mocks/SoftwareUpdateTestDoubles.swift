import CryptoKit
import Foundation
import KeyFlowCore

@testable import KeyFlowApp

/// Signs manifests the way a release does, with a key the test trusts.
struct UpdateSigningFixture: Sendable {
    let key = Curve25519.Signing.PrivateKey()

    var publicKey: String { key.publicKey.rawRepresentation.base64EncodedString() }

    func manifest(build: Int = 10, version: String = "0.3.0", minimumSystemVersion: String = "15.0") -> UpdateManifest {
        UpdateManifest(
            bundleIdentifier: "app.keyflow.desktop",
            version: version,
            build: build,
            minimumSystemVersion: minimumSystemVersion,
            publishedAt: Date(timeIntervalSince1970: 1_800_000_000),
            archive: .init(
                url: URL(string: "https://github.com/mayankhansraj12/KeyFlow/releases/download/v\(version)/KeyFlow.zip")
                    ?? URL(fileURLWithPath: "/"),
                size: 4,
                sha256: String(repeating: "0", count: 64)
            ),
            releaseNotes: "**New** in \(version).",
            releaseNotesURL: nil
        )
    }

    func signed(_ manifest: UpdateManifest) throws -> Data {
        try SignedUpdateManifest.signed(manifest, with: key)
    }

    func configuration(build: Int = 9, reason: String? = nil) -> SoftwareUpdateConfiguration {
        SoftwareUpdateConfiguration(
            bundleIdentifier: "app.keyflow.desktop",
            version: "0.2.0",
            build: build,
            bundleURL: URL(fileURLWithPath: "/Applications/KeyFlow.app"),
            manifestURL: URL(
                string: "https://github.com/mayankhansraj12/KeyFlow/releases/latest/download/KeyFlow-update.json"),
            publicKeys: [publicKey],
            unavailableReason: reason
        )
    }
}

/// Serves a fixed manifest response and writes downloads to disk.
final class FakeUpdateTransport: UpdateTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var manifestResult: Result<Data, any Error>
    private var _fetchCount = 0
    private var _fetchedURLs: [URL] = []
    private var _downloads: [URL] = []
    var downloadError: (any Error)?
    /// When set, downloads wait this long (cancellable) before finishing.
    var downloadDelay: Duration?

    init(manifest: Result<Data, any Error>) {
        manifestResult = manifest
    }

    var fetchCount: Int { lock.withLock { _fetchCount } }
    var fetchedURLs: [URL] { lock.withLock { _fetchedURLs } }
    var downloads: [URL] { lock.withLock { _downloads } }

    func respond(with result: Result<Data, any Error>) {
        lock.withLock { manifestResult = result }
    }

    func fetch(_ url: URL, maximumBytes: Int) async throws -> Data {
        let result = lock.withLock { () -> Result<Data, any Error> in
            _fetchCount += 1
            _fetchedURLs.append(url)
            return manifestResult
        }
        return try result.get()
    }

    func download(
        _ url: URL,
        expectedBytes: Int,
        to destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        lock.withLock { _downloads.append(url) }
        progress(0.5)
        if let downloadDelay { try await Task.sleep(for: downloadDelay) }
        if let downloadError { throw downloadError }
        try Data("ZIP!".utf8).write(to: destination)
        progress(1)
    }
}

/// Records what the controller asked it to do; never touches an installed app.
final class FakeUpdateInstaller: UpdateInstalling, @unchecked Sendable {
    private let lock = NSLock()
    let directory: URL
    var prepareError: (any Error)?
    var installError: (any Error)?
    private var _prepared: [Int] = []
    private var _installed: [Int] = []
    private var _discarded: [Int] = []
    private var _leftoversRemoved = 0

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyFlowUpdateTests-\(UUID().uuidString)", isDirectory: true)
    }

    var prepared: [Int] { lock.withLock { _prepared } }
    var installed: [Int] { lock.withLock { _installed } }
    var discarded: [Int] { lock.withLock { _discarded } }
    var leftoversRemoved: Int { lock.withLock { _leftoversRemoved } }

    func prepare(archiveAt archive: URL, manifest: UpdateManifest) throws -> StagedUpdate {
        if let prepareError { throw prepareError }
        lock.withLock { _prepared.append(manifest.build) }
        return StagedUpdate(
            manifest: manifest,
            applicationURL: directory.appendingPathComponent("KeyFlow.app"),
            stagingDirectory: directory
        )
    }

    func install(_ update: StagedUpdate) throws {
        if let installError { throw installError }
        lock.withLock { _installed.append(update.manifest.build) }
    }

    func discard(_ update: StagedUpdate) {
        lock.withLock { _discarded.append(update.manifest.build) }
    }

    func downloadsDirectory() throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func removeLeftovers() {
        lock.withLock { _leftoversRemoved += 1 }
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}

struct FakeCodeSignatureInspector: CodeSignatureInspecting {
    var requirement: Result<String, CodeSignatureError> = .success(#"identifier "app.keyflow.desktop""#)

    func runningApplicationRequirement() throws -> String { try requirement.get() }
    func validate(bundleAt url: URL, requirement: String) throws {}
}

@MainActor
final class RecordingUpdatePresenter: SoftwareUpdatePresenting {
    private(set) var presentations: [Bool] = []

    func present(activating: Bool) {
        presentations.append(activating)
    }
}
