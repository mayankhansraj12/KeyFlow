import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

/// Exercises the installer against real files in a temporary folder that
/// stands in for /Applications; the installed KeyFlow is never touched.
@Suite("Update installer", .serialized)
struct UpdateInstallerTests {
    private final class Sandbox {
        let root: URL
        let applications: URL
        let destination: URL
        let working: URL

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("KeyFlowInstallerTests-\(UUID().uuidString)", isDirectory: true)
            applications = root.appendingPathComponent("Applications", isDirectory: true)
            destination = applications.appendingPathComponent("KeyFlow.app", isDirectory: true)
            working = root.appendingPathComponent("Support/Updates", isDirectory: true)
            try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
            try Self.makeApplication(at: destination, version: "0.2.0", build: "9")
        }

        deinit {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: applications.path)
            try? FileManager.default.removeItem(at: root)
        }

        static func makeApplication(
            at url: URL,
            version: String,
            build: String,
            identifier: String = "app.keyflow.desktop"
        ) throws {
            let contents = url.appendingPathComponent("Contents", isDirectory: true)
            try FileManager.default.createDirectory(
                at: contents.appendingPathComponent("MacOS", isDirectory: true),
                withIntermediateDirectories: true
            )
            let info: [String: Any] = [
                "CFBundleIdentifier": identifier,
                "CFBundleShortVersionString": version,
                "CFBundleVersion": build,
                "CFBundleExecutable": "KeyFlowApp",
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
            try Data("build \(build)".utf8).write(to: contents.appendingPathComponent("MacOS/KeyFlowApp"))
        }

        /// Zips `applications` with ditto, as the release does, and returns a
        /// manifest whose size and checksum describe it.
        func archive(applications names: [String] = ["KeyFlow.app"], version: String = "0.3.0", build: String = "10")
            throws -> (URL, UpdateManifest)
        {
            let source = root.appendingPathComponent("Build-\(UUID().uuidString)", isDirectory: true)
            for name in names {
                try Self.makeApplication(at: source.appendingPathComponent(name), version: version, build: build)
            }
            let zip = root.appendingPathComponent("KeyFlow-\(UUID().uuidString).zip")
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-c", "-k", source.path, zip.path]
            try ditto.run()
            ditto.waitUntilExit()
            let size = try #require(try FileManager.default.attributesOfItem(atPath: zip.path)[.size] as? Int)
            let manifest = UpdateManifest(
                bundleIdentifier: "app.keyflow.desktop",
                version: "0.3.0",
                build: 10,
                minimumSystemVersion: "15.0",
                publishedAt: .now,
                archive: .init(
                    url: try #require(URL(string: "https://github.com/x/y/KeyFlow.zip")),
                    size: size,
                    sha256: try UpdateInstaller.sha256(of: zip)
                ),
                releaseNotes: ""
            )
            return (zip, manifest)
        }

        func installer(inspector: any CodeSignatureInspecting = FakeCodeSignatureInspector(), at url: URL? = nil)
            -> UpdateInstaller
        {
            UpdateInstaller(
                destination: url ?? destination,
                bundleIdentifier: "app.keyflow.desktop",
                requirement: #"identifier "app.keyflow.desktop""#,
                inspector: inspector,
                workingDirectory: working
            )
        }

        func build(of application: URL) throws -> String? {
            let data = try Data(contentsOf: application.appendingPathComponent("Contents/Info.plist"))
            let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            return info?["CFBundleVersion"] as? String
        }
    }

    private struct RejectingInspector: CodeSignatureInspecting {
        func runningApplicationRequirement() throws -> String { "" }
        func validate(bundleAt url: URL, requirement: String) throws { throw CodeSignatureError.invalid(-67050) }
    }

    @Test("A verified update replaces the app atomically and the old one is kept")
    func installSwapsAndKeepsPrevious() throws {
        let sandbox = try Sandbox()
        let (zip, manifest) = try sandbox.archive()
        let installer = sandbox.installer()
        let staged = try installer.prepare(archiveAt: zip, manifest: manifest)
        #expect(try sandbox.build(of: staged.applicationURL) == "10")
        #expect(try sandbox.build(of: sandbox.destination) == "9")

        try installer.install(staged)
        #expect(try sandbox.build(of: sandbox.destination) == "10")
        let previous = sandbox.working.appendingPathComponent("Previous/KeyFlow.app")
        #expect(try sandbox.build(of: previous) == "9")
        #expect(!FileManager.default.fileExists(atPath: staged.stagingDirectory.path))
    }

    @Test("A download that does not match its signed checksum is never unpacked")
    func checksumMismatch() throws {
        let sandbox = try Sandbox()
        var (zip, manifest) = try sandbox.archive()
        manifest.archive.sha256 = String(repeating: "f", count: 64)
        #expect(throws: UpdateInstallError.checksumMismatch) {
            try sandbox.installer().prepare(archiveAt: zip, manifest: manifest)
        }
    }

    @Test("The unpacked app must be exactly the promised KeyFlow version")
    func identityMismatch() throws {
        let sandbox = try Sandbox()
        let (zip, manifest) = try sandbox.archive(build: "11")
        #expect(throws: UpdateInstallError.wrongBundle("0.3.0 (11)")) {
            try sandbox.installer().prepare(archiveAt: zip, manifest: manifest)
        }
        let (twoApps, twoManifest) = try sandbox.archive(applications: ["KeyFlow.app", "Other.app"])
        #expect(throws: UpdateInstallError.missingApplication) {
            try sandbox.installer().prepare(archiveAt: twoApps, manifest: twoManifest)
        }
        let corrupt = sandbox.root.appendingPathComponent("corrupt.zip")
        try Data("not a zip".utf8).write(to: corrupt)
        var corruptManifest = manifest
        corruptManifest.archive.sha256 = try UpdateInstaller.sha256(of: corrupt)
        #expect(throws: UpdateInstallError.extractionFailed(1)) {
            try sandbox.installer().prepare(archiveAt: corrupt, manifest: corruptManifest)
        }
    }

    @Test("An update signed by anyone else is rejected and leaves no staged copy")
    func signatureRejected() throws {
        let sandbox = try Sandbox()
        let (zip, manifest) = try sandbox.archive()
        #expect(throws: CodeSignatureError.invalid(-67050)) {
            try sandbox.installer(inspector: RejectingInspector()).prepare(archiveAt: zip, manifest: manifest)
        }
        #expect(try sandbox.build(of: sandbox.destination) == "9")
    }

    @Test("A read-only or translocated location is reported instead of half-installed")
    func unwritableDestinations() throws {
        let sandbox = try Sandbox()
        let (zip, manifest) = try sandbox.archive()
        let installer = sandbox.installer()
        let staged = try installer.prepare(archiveAt: zip, manifest: manifest)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: sandbox.applications.path)
        #expect(throws: UpdateInstallError.destinationNotWritable(sandbox.applications.path)) {
            try installer.install(staged)
        }
        #expect(try sandbox.build(of: sandbox.destination) == "9")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sandbox.applications.path)

        let translocated = URL(fileURLWithPath: "/private/var/folders/xy/AppTranslocation/ABC/d/KeyFlow.app")
        #expect(throws: UpdateInstallError.translocated) {
            try sandbox.installer(at: translocated).install(staged)
        }
        installer.discard(staged)
        #expect(!FileManager.default.fileExists(atPath: staged.stagingDirectory.path))
    }

    @Test("Leftover downloads from an earlier launch are removed")
    func leftoversRemoved() throws {
        let sandbox = try Sandbox()
        let installer = sandbox.installer()
        let downloads = try installer.downloadsDirectory()
        try Data("old".utf8).write(to: downloads.appendingPathComponent("KeyFlow-8.zip"))
        installer.removeLeftovers()
        #expect(!FileManager.default.fileExists(atPath: downloads.path))
    }

    @Test("Code-signature validation accepts only a bundle that satisfies the requirement")
    func securityInspectorValidatesSignatures() throws {
        let sandbox = try Sandbox()
        let bundle = sandbox.root.appendingPathComponent("Signed.app", isDirectory: true)
        try Sandbox.makeApplication(at: bundle, version: "1.0.0", build: "1", identifier: "app.keyflow.signing-test")
        let executable = bundle.appendingPathComponent("Contents/MacOS/KeyFlowApp")
        try FileManager.default.removeItem(at: executable)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: executable)
        let inspector = SecurityCodeSignatureInspector()
        #expect(throws: CodeSignatureError.self) {
            try inspector.validate(bundleAt: bundle, requirement: #"identifier "app.keyflow.signing-test""#)
        }

        let codesign = Process()
        codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesign.arguments = ["--force", "--sign", "-", "--identifier", "app.keyflow.signing-test", bundle.path]
        codesign.standardError = FileHandle.nullDevice
        try codesign.run()
        codesign.waitUntilExit()
        try #require(codesign.terminationStatus == 0)

        try inspector.validate(bundleAt: bundle, requirement: #"identifier "app.keyflow.signing-test""#)
        #expect(throws: CodeSignatureError.self) {
            try inspector.validate(bundleAt: bundle, requirement: #"identifier "app.keyflow.desktop""#)
        }
        #expect(SecurityCodeSignatureInspector.isCertificateBased(#"identifier "a" and certificate root = H"00""#))
        #expect(SecurityCodeSignatureInspector.isCertificateBased(#"anchor apple generic and identifier "a""#))
        #expect(!SecurityCodeSignatureInspector.isCertificateBased(#"cdhash H"0123""#))
    }
}
