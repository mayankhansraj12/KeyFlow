import CryptoKit
import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Signed update manifest")
struct UpdateManifestTests {
    /// Produced by `Scripts/update-signing.swift sign-manifest` with a throwaway
    /// key. If the script and the app's verifier ever disagree on the format,
    /// this test fails before a release could be published that no installed
    /// copy can read.
    static let scriptPublicKey = "oyIwf89R87LhVMqTn1XbzWmM1ktzM4QeVZsdMjiqfjM="
    static let scriptEnvelope = """
        {
          "format" : "keyflow-update-manifest-v1",
          "payload" : "eyJhcmNoaXZlIjp7InNoYTI1NiI6IjcwNTIzOWNmODBhYWZiZGMyMjFiYmZmNDVhOGU1MjEyNDZhZGU4NDYzMDQ0OGQ0NGMwNjJlZGFhZjhjMjg2OGQiLCJzaXplIjoyNCwidXJsIjoiaHR0cHM6XC9cL2dpdGh1Yi5jb21cL21heWFua2hhbnNyYWoxMlwvS2V5Rmxvd1wvcmVsZWFzZXNcL2Rvd25sb2FkXC92MC4zLjBcL0tleUZsb3ctMC4zLjAuemlwIn0sImJ1aWxkIjoxMCwiYnVuZGxlSWRlbnRpZmllciI6ImFwcC5rZXlmbG93LmRlc2t0b3AiLCJtaW5pbXVtU3lzdGVtVmVyc2lvbiI6IjE1LjAiLCJwdWJsaXNoZWRBdCI6IjIwMjYtMTItMDhUMTk6MDQ6NTJaIiwicmVsZWFzZU5vdGVzIjoiKipLZXlGbG93IDAuMy4wKipcblxuLSBGaXhlcyB0aGUgKnNjcmVlbnNob3QqIGRyYWcuIiwicmVsZWFzZU5vdGVzVVJMIjoiaHR0cHM6XC9cL2dpdGh1Yi5jb21cL21heWFua2hhbnNyYWoxMlwvS2V5Rmxvd1wvcmVsZWFzZXNcL3RhZ1wvdjAuMy4wIiwic2NoZW1hVmVyc2lvbiI6MSwidmVyc2lvbiI6IjAuMy4wIn0=",
          "signature" : "bh2VcLtirdUIQKfDpe1tmwibDhuFkv67GEVoM4CgVDmftjoK6uFB\\/1BeFrj7dYBb3d9Jgnr1JjNJfbtKnYoXAQ=="
        }
        """

    private let key = Curve25519.Signing.PrivateKey()

    private var publicKey: String { key.publicKey.rawRepresentation.base64EncodedString() }

    private func verifier(keys: [String]? = nil) throws -> UpdateManifestVerifier {
        try UpdateManifestVerifier(publicKeys: keys ?? [publicKey], bundleIdentifier: "app.keyflow.desktop")
    }

    static func manifest(
        version: String = "0.3.0",
        build: Int = 10,
        archiveURL: String = "https://github.com/mayankhansraj12/KeyFlow/releases/download/v0.3.0/KeyFlow-0.3.0.zip"
    ) -> UpdateManifest {
        UpdateManifest(
            bundleIdentifier: "app.keyflow.desktop",
            version: version,
            build: build,
            minimumSystemVersion: "15.0",
            publishedAt: Date(timeIntervalSince1970: 1_800_000_000),
            archive: .init(
                url: URL(string: archiveURL) ?? URL(fileURLWithPath: "/invalid"),
                size: 1_024,
                sha256: String(repeating: "ab", count: 32)
            ),
            releaseNotes: "Fixes the screenshot drag.",
            releaseNotesURL: URL(string: "https://github.com/mayankhansraj12/KeyFlow/releases/tag/v0.3.0")
        )
    }

    private func rejection(_ data: Data, keys: [String]? = nil) throws -> UpdateManifestError? {
        do {
            _ = try verifier(keys: keys).verify(data)
            return nil
        } catch let error as UpdateManifestError {
            return error
        }
    }

    private func rejection(of manifest: UpdateManifest) throws -> UpdateManifestError? {
        try rejection(SignedUpdateManifest.signed(manifest, with: key))
    }

    @Test("A manifest written by the release script verifies in the app")
    func releaseScriptFormatIsAccepted() throws {
        let verifier = try UpdateManifestVerifier(
            publicKeys: [Self.scriptPublicKey],
            bundleIdentifier: "app.keyflow.desktop"
        )
        let manifest = try verifier.verify(Data(Self.scriptEnvelope.utf8))
        #expect(manifest.version == "0.3.0")
        #expect(manifest.build == 10)
        #expect(manifest.archive.size == 24)
        #expect(manifest.archive.sha256 == "705239cf80aafbdc221bbff45a8e521246ade84630448d44c062edaaf8c2868d")
        #expect(manifest.releaseNotes.contains("**KeyFlow 0.3.0**"))
        #expect(manifest.publishedAt == Date(timeIntervalSince1970: 1_796_756_692))
    }

    @Test("A signed manifest round-trips unchanged")
    func signedManifestRoundTrips() throws {
        let original = Self.manifest()
        let verified = try verifier().verify(SignedUpdateManifest.signed(original, with: key))
        #expect(verified == original)
    }

    @Test("Any change to the signed bytes is rejected")
    func tamperedPayloadIsRejected() throws {
        let data = try SignedUpdateManifest.signed(Self.manifest(), with: key)
        var envelope = try JSONDecoder().decode(SignedUpdateManifest.self, from: data)
        var payload = try #require(Data(base64Encoded: envelope.payload))
        let index = try #require(payload.firstIndex(of: UInt8(ascii: "1")))
        payload[index] = UInt8(ascii: "9")
        envelope.payload = payload.base64EncodedString()
        #expect(try rejection(JSONEncoder().encode(envelope)) == .untrustedSignature)
    }

    @Test("Only listed keys are trusted, and any listed key is accepted during rotation")
    func onlyTrustedKeysAreAccepted() throws {
        let other = Curve25519.Signing.PrivateKey()
        let signedByOther = try SignedUpdateManifest.signed(Self.manifest(), with: other)
        #expect(try rejection(signedByOther) == .untrustedSignature)
        let otherKey = other.publicKey.rawRepresentation.base64EncodedString()
        #expect(try rejection(signedByOther, keys: [publicKey, otherKey]) == nil)
    }

    @Test("Missing or malformed trusted keys disable verification")
    func invalidTrustedKeys() {
        #expect(throws: UpdateManifestError.noTrustedKeys) {
            try UpdateManifestVerifier(publicKeys: ["", "  "], bundleIdentifier: "app.keyflow.desktop")
        }
        #expect(throws: UpdateManifestError.invalidPublicKey) {
            try UpdateManifestVerifier(publicKeys: ["bm90LWEta2V5"], bundleIdentifier: "app.keyflow.desktop")
        }
    }

    @Test("Oversized, unreadable, and unknown-format files are rejected before verification")
    func malformedEnvelopes() throws {
        #expect(try rejection(Data(count: UpdateManifestVerifier.maximumEnvelopeSize + 1)) == .tooLarge)
        #expect(try rejection(Data("not json".utf8)) == .malformedEnvelope)
        let signed = try SignedUpdateManifest.signed(Self.manifest(), with: key)
        var envelope = try JSONDecoder().decode(SignedUpdateManifest.self, from: signed)
        envelope.format = "keyflow-update-manifest-v9"
        #expect(try rejection(JSONEncoder().encode(envelope)) == .malformedEnvelope)
        envelope.format = SignedUpdateManifest.currentFormat
        envelope.signature = "%%%"
        #expect(try rejection(JSONEncoder().encode(envelope)) == .malformedEnvelope)
    }

    @Test("A signed payload in an unknown schema or shape is not installed")
    func unsupportedSchemaAndShape() throws {
        var future = Self.manifest()
        future.schemaVersion = 2
        #expect(try rejection(of: future) == .unsupportedSchema(2))

        let payload = Data(#"{"schemaVersion":1,"version":"0.3.0"}"#.utf8)
        let envelope = SignedUpdateManifest(
            payload: payload.base64EncodedString(),
            signature: try key.signature(for: payload).base64EncodedString()
        )
        #expect(try rejection(JSONEncoder().encode(envelope)) == .malformedPayload)
    }

    @Test("Identity, version, and system requirement must be valid")
    func identityAndVersionValidation() throws {
        var manifest = Self.manifest()
        manifest.bundleIdentifier = "com.example.other"
        #expect(try rejection(of: manifest) == .wrongApplication("com.example.other"))
        #expect(try rejection(of: Self.manifest(version: "three")) == .invalidVersion("three"))
        #expect(try rejection(of: Self.manifest(version: "1.2.3-beta.1")) == nil)
        #expect(try rejection(of: Self.manifest(build: 0)) == .invalidBuild(0))
        manifest = Self.manifest()
        manifest.minimumSystemVersion = "fifteen"
        #expect(try rejection(of: manifest) == .invalidMinimumSystemVersion("fifteen"))
    }

    @Test("The archive must be a bounded ZIP with a SHA-256 at a trusted HTTPS host")
    func archiveValidation() throws {
        var manifest = Self.manifest()
        manifest.archive.size = 0
        #expect(try rejection(of: manifest) == .invalidArchive("size 0"))
        manifest.archive.size = UpdateManifestVerifier.maximumArchiveSize + 1
        #expect(try rejection(of: manifest) == .invalidArchive("size \(UpdateManifestVerifier.maximumArchiveSize + 1)"))
        manifest = Self.manifest()
        manifest.archive.sha256 = "ABC"
        #expect(try rejection(of: manifest) == .invalidArchive("checksum"))

        let dmg = "https://github.com/mayankhansraj12/KeyFlow/releases/download/v0.3.0/KeyFlow.dmg"
        #expect(try rejection(of: Self.manifest(archiveURL: dmg)) == .invalidArchive("not a ZIP archive"))
        for untrusted in [
            "http://github.com/mayankhansraj12/KeyFlow/KeyFlow.zip",
            "https://example.com/KeyFlow.zip",
            "https://user@github.com/KeyFlow.zip",
        ] {
            #expect(try rejection(of: Self.manifest(archiveURL: untrusted)) == .untrustedLocation(untrusted))
        }
    }

    @Test("Release notes are bounded and linked over HTTPS")
    func releaseNotesValidation() throws {
        var manifest = Self.manifest()
        manifest.releaseNotesURL = URL(string: "http://github.com/notes")
        #expect(try rejection(of: manifest) == .untrustedLocation("http://github.com/notes"))
        manifest = Self.manifest()
        manifest.releaseNotes = String(repeating: "a", count: UpdateManifestVerifier.maximumReleaseNotesLength + 1)
        #expect(try rejection(of: manifest) == .releaseNotesTooLong)
        manifest.releaseNotes = ""
        manifest.releaseNotesURL = nil
        #expect(try rejection(of: manifest) == nil)
    }

    @Test("Every rejection explains itself")
    func everyErrorHasAnExplanation() {
        let errors: [UpdateManifestError] = [
            .noTrustedKeys, .invalidPublicKey, .tooLarge, .malformedEnvelope, .untrustedSignature,
            .malformedPayload, .unsupportedSchema(2), .wrongApplication("x"), .invalidVersion("x"),
            .invalidBuild(0), .invalidMinimumSystemVersion("x"), .invalidArchive("x"),
            .untrustedLocation("x"), .releaseNotesTooLong,
        ]
        for error in errors {
            #expect(!error.userFacingDescription.isEmpty)
        }
        #expect(UpdateManifestError.unsupportedSchema(7).userFacingDescription.contains("7"))
    }
}
