import CryptoKit
import Foundation
import KeyFlowCore

/// A downloaded release that passed every check and waits, extracted on the
/// same volume as the installed copy, to be swapped into place.
struct StagedUpdate: Equatable, Sendable {
    let manifest: UpdateManifest
    let applicationURL: URL
    let stagingDirectory: URL
}

enum UpdateInstallError: Error, Equatable, Sendable {
    case checksumMismatch
    case extractionFailed(Int32)
    case missingApplication
    case wrongBundle(String)
    case translocated
    case destinationNotWritable(String)
    /// macOS refused the replacement (for example App Management protection).
    case replacementDenied
    case swapFailed(Int32)

    var userFacingDescription: String {
        switch self {
        case .checksumMismatch:
            "The downloaded update did not match its published checksum and was discarded."
        case .extractionFailed, .missingApplication:
            "The downloaded update could not be unpacked."
        case .wrongBundle:
            "The downloaded update is not the KeyFlow version it claims to be and was discarded."
        case .translocated:
            "macOS is running KeyFlow from a temporary location, so it cannot update itself. Move KeyFlow to the Applications folder, open it from there, and try again."
        case let .destinationNotWritable(folder):
            "KeyFlow cannot replace itself in \(folder) because that folder is not writable for your account. Download the new version from GitHub and replace KeyFlow manually."
        case .replacementDenied:
            "macOS did not allow KeyFlow to replace itself. Allow KeyFlow under System Settings › Privacy & Security › App Management and try again, or download the new version from GitHub. The current version was left unchanged."
        case .swapFailed:
            "KeyFlow could not replace its application bundle. The current version was left unchanged."
        }
    }
}

protocol UpdateInstalling: Sendable {
    /// Verifies and unpacks a downloaded archive. Nothing installed changes.
    func prepare(archiveAt archive: URL, manifest: UpdateManifest) throws -> StagedUpdate
    /// Atomically exchanges the installed bundle with the staged one. The
    /// running process keeps executing the old code until it relaunches.
    func install(_ update: StagedUpdate) throws
    func discard(_ update: StagedUpdate)
    /// Downloads folder for archives; created on demand.
    func downloadsDirectory() throws -> URL
    /// Removes archives and staging folders an earlier launch left behind.
    func removeLeftovers()
}

struct UpdateInstaller: UpdateInstalling {
    /// The installed bundle being replaced (the running copy's bundle URL).
    let destination: URL
    let bundleIdentifier: String
    /// Designated requirement every update must satisfy.
    let requirement: String
    let inspector: any CodeSignatureInspecting
    /// Holds `Downloads/` and `Previous/` (the last replaced version).
    let workingDirectory: URL

    static func defaultWorkingDirectory() -> URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("KeyFlow/Updates", isDirectory: true)
    }

    func downloadsDirectory() throws -> URL {
        let directory = workingDirectory.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func prepare(archiveAt archive: URL, manifest: UpdateManifest) throws -> StagedUpdate {
        guard try Self.sha256(of: archive) == manifest.archive.sha256 else {
            throw UpdateInstallError.checksumMismatch
        }
        let staging = try FileManager.default.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: destination,
            create: true
        )
        do {
            let extracted = staging.appendingPathComponent("Extracted", isDirectory: true)
            try Self.extract(archive, into: extracted)
            let application = try Self.singleApplication(in: extracted)
            try validateIdentity(of: application, manifest: manifest)
            try inspector.validate(bundleAt: application, requirement: requirement)
            return StagedUpdate(manifest: manifest, applicationURL: application, stagingDirectory: staging)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    func install(_ update: StagedUpdate) throws {
        guard !destination.path.contains("/AppTranslocation/") else { throw UpdateInstallError.translocated }
        let folder = destination.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: folder.path),
            FileManager.default.isWritableFile(atPath: destination.path)
        else { throw UpdateInstallError.destinationNotWritable(folder.path) }
        // Checked again immediately before the swap, so a staged copy changed
        // after preparation is never installed.
        try validateIdentity(of: update.applicationURL, manifest: update.manifest)
        try inspector.validate(bundleAt: update.applicationURL, requirement: requirement)

        guard renamex_np(update.applicationURL.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
            let code = errno
            throw code == EPERM || code == EACCES
                ? UpdateInstallError.replacementDenied : UpdateInstallError.swapFailed(code)
        }

        // After the swap the staged path holds the version just replaced.
        keepPreviousVersion(update.applicationURL)
        try? FileManager.default.removeItem(at: update.stagingDirectory)
    }

    func discard(_ update: StagedUpdate) {
        try? FileManager.default.removeItem(at: update.stagingDirectory)
    }

    func removeLeftovers() {
        let downloads = workingDirectory.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.removeItem(at: downloads)
    }

    private func keepPreviousVersion(_ replaced: URL) {
        let previousFolder = workingDirectory.appendingPathComponent("Previous", isDirectory: true)
        let previous = previousFolder.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: previousFolder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: previous.path) {
                try FileManager.default.removeItem(at: previous)
            }
            try FileManager.default.moveItem(at: replaced, to: previous)
        } catch {
            KeyFlowLog.updates.error(
                "Could not keep the previous version: \(error.localizedDescription, privacy: .private)"
            )
        }
    }

    private func validateIdentity(of application: URL, manifest: UpdateManifest) throws {
        let plistURL = application.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
            let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { throw UpdateInstallError.missingApplication }
        let identifier = info["CFBundleIdentifier"] as? String ?? ""
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        let build = info["CFBundleVersion"] as? String ?? ""
        guard identifier == bundleIdentifier else { throw UpdateInstallError.wrongBundle(identifier) }
        guard version == manifest.version, build == String(manifest.build) else {
            throw UpdateInstallError.wrongBundle("\(version) (\(build))")
        }
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func extract(_ archive: URL, into directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", archive.path, directory.path]
        ditto.standardOutput = FileHandle.nullDevice
        ditto.standardError = FileHandle.nullDevice
        do {
            try ditto.run()
        } catch {
            throw UpdateInstallError.extractionFailed(-1)
        }
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else {
            throw UpdateInstallError.extractionFailed(ditto.terminationStatus)
        }
    }

    /// The archive must contain exactly one application bundle at its top level.
    private static func singleApplication(in directory: URL) throws -> URL {
        let items = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )
        let applications = items.filter { $0.pathExtension == "app" }
        guard applications.count == 1, let application = applications.first,
            (try? application.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true
        else { throw UpdateInstallError.missingApplication }
        return application
    }
}
