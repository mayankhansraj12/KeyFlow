import CryptoKit
import Foundation

/// A release the in-app updater may install. Each GitHub release publishes one,
/// signed, as `KeyFlow-update.json` next to the ZIP it describes.
public struct UpdateManifest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public struct Archive: Codable, Equatable, Sendable {
        /// HTTPS location of the ZIP that contains `KeyFlow.app`.
        public var url: URL
        /// Exact size in bytes; a download of any other size is rejected.
        public var size: Int
        /// Lowercase hexadecimal SHA-256 of the ZIP.
        public var sha256: String

        public init(url: URL, size: Int, sha256: String) {
            self.url = url
            self.size = size
            self.sha256 = sha256
        }
    }

    public var schemaVersion: Int
    public var bundleIdentifier: String
    /// `CFBundleShortVersionString` of the release.
    public var version: String
    /// `CFBundleVersion` of the release; updates must strictly increase it.
    public var build: Int
    public var minimumSystemVersion: String
    public var publishedAt: Date
    public var archive: Archive
    public var releaseNotes: String
    public var releaseNotesURL: URL?

    public init(
        schemaVersion: Int = UpdateManifest.currentSchemaVersion,
        bundleIdentifier: String,
        version: String,
        build: Int,
        minimumSystemVersion: String,
        publishedAt: Date,
        archive: Archive,
        releaseNotes: String,
        releaseNotesURL: URL? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.build = build
        self.minimumSystemVersion = minimumSystemVersion
        self.publishedAt = publishedAt
        self.archive = archive
        self.releaseNotes = releaseNotes
        self.releaseNotesURL = releaseNotesURL
    }
}

/// The published file: the manifest's exact JSON bytes and an Ed25519
/// signature over those bytes. Signing the bytes, not a re-encoding, means the
/// signer and the app never need to agree on JSON canonicalization.
public struct SignedUpdateManifest: Codable, Equatable, Sendable {
    public static let currentFormat = "keyflow-update-manifest-v1"

    public var format: String
    /// Base64 of the manifest's UTF-8 JSON.
    public var payload: String
    /// Base64 of the 64-byte Ed25519 signature over the decoded payload.
    public var signature: String

    public init(format: String = SignedUpdateManifest.currentFormat, payload: String, signature: String) {
        self.format = format
        self.payload = payload
        self.signature = signature
    }

    /// Encodes and signs `manifest`. Release tooling uses an equivalent script;
    /// this keeps the format defined beside its verifier.
    public static func signed(
        _ manifest: UpdateManifest,
        with privateKey: Curve25519.Signing.PrivateKey
    ) throws -> Data {
        let payload = try UpdateManifestCoding.encoder().encode(manifest)
        let signature = try privateKey.signature(for: payload)
        let envelope = SignedUpdateManifest(
            payload: payload.base64EncodedString(),
            signature: signature.base64EncodedString()
        )
        return try UpdateManifestCoding.encoder().encode(envelope)
    }
}

public enum UpdateManifestError: Error, Equatable, Sendable {
    case noTrustedKeys
    case invalidPublicKey
    case tooLarge
    case malformedEnvelope
    case untrustedSignature
    case malformedPayload
    case unsupportedSchema(Int)
    case wrongApplication(String)
    case invalidVersion(String)
    case invalidBuild(Int)
    case invalidMinimumSystemVersion(String)
    case invalidArchive(String)
    case untrustedLocation(String)
    case releaseNotesTooLong

    public var userFacingDescription: String {
        switch self {
        case .noTrustedKeys, .invalidPublicKey:
            "This build of KeyFlow has no valid update-signing key, so it cannot verify updates."
        case .tooLarge, .malformedEnvelope, .malformedPayload:
            "The update information could not be read."
        case .untrustedSignature:
            "The update information is not signed by the KeyFlow release key and was ignored."
        case let .unsupportedSchema(version):
            "The update information uses format \(version), which this version of KeyFlow cannot read."
        case .wrongApplication:
            "The update information describes a different application."
        case .invalidVersion, .invalidBuild, .invalidMinimumSystemVersion, .invalidArchive, .releaseNotesTooLong:
            "The update information is incomplete or invalid."
        case .untrustedLocation:
            "The update download is not hosted at a trusted location."
        }
    }
}

/// Checks a downloaded `SignedUpdateManifest` against the update-signing keys
/// built into the app and returns its manifest only when every field is valid.
public struct UpdateManifestVerifier: Sendable {
    public static let maximumEnvelopeSize = 256 * 1024
    public static let maximumArchiveSize = 512 * 1024 * 1024
    public static let maximumReleaseNotesLength = 20_000
    public static let defaultArchiveHosts: Set<String> = ["github.com"]

    public let bundleIdentifier: String
    public let archiveHosts: Set<String>
    private let publicKeys: [Curve25519.Signing.PublicKey]

    /// `publicKeys` are base64 raw 32-byte Ed25519 keys. Several keys allow a
    /// signing key to be rotated: a release signed by any of them is accepted.
    public init(
        publicKeys: [String],
        bundleIdentifier: String,
        archiveHosts: Set<String> = UpdateManifestVerifier.defaultArchiveHosts
    ) throws {
        let keys = publicKeys.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !keys.isEmpty else { throw UpdateManifestError.noTrustedKeys }
        self.publicKeys = try keys.map { encoded in
            guard let raw = Data(base64Encoded: encoded),
                let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
            else { throw UpdateManifestError.invalidPublicKey }
            return key
        }
        self.bundleIdentifier = bundleIdentifier
        self.archiveHosts = archiveHosts
    }

    public func verify(_ data: Data) throws -> UpdateManifest {
        guard data.count <= Self.maximumEnvelopeSize else { throw UpdateManifestError.tooLarge }
        guard let envelope = try? UpdateManifestCoding.decoder().decode(SignedUpdateManifest.self, from: data),
            envelope.format == SignedUpdateManifest.currentFormat,
            let payload = Data(base64Encoded: envelope.payload),
            let signature = Data(base64Encoded: envelope.signature)
        else { throw UpdateManifestError.malformedEnvelope }
        guard publicKeys.contains(where: { $0.isValidSignature(signature, for: payload) }) else {
            throw UpdateManifestError.untrustedSignature
        }
        // The schema is read before the full decode so a future format is
        // reported as unsupported rather than as malformed.
        if let header = try? UpdateManifestCoding.decoder().decode(SchemaHeader.self, from: payload),
            header.schemaVersion != UpdateManifest.currentSchemaVersion
        {
            throw UpdateManifestError.unsupportedSchema(header.schemaVersion)
        }
        guard let manifest = try? UpdateManifestCoding.decoder().decode(UpdateManifest.self, from: payload) else {
            throw UpdateManifestError.malformedPayload
        }
        try validate(manifest)
        return manifest
    }

    private func validate(_ manifest: UpdateManifest) throws {
        guard manifest.bundleIdentifier == bundleIdentifier else {
            throw UpdateManifestError.wrongApplication(manifest.bundleIdentifier)
        }
        guard manifest.version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.-]+)?/) != nil else {
            throw UpdateManifestError.invalidVersion(manifest.version)
        }
        guard manifest.build > 0 else { throw UpdateManifestError.invalidBuild(manifest.build) }
        guard SystemVersion(manifest.minimumSystemVersion) != nil else {
            throw UpdateManifestError.invalidMinimumSystemVersion(manifest.minimumSystemVersion)
        }
        let archive = manifest.archive
        guard (1...Self.maximumArchiveSize).contains(archive.size) else {
            throw UpdateManifestError.invalidArchive("size \(archive.size)")
        }
        guard archive.sha256.wholeMatch(of: /[0-9a-f]{64}/) != nil else {
            throw UpdateManifestError.invalidArchive("checksum")
        }
        guard archive.url.pathExtension.lowercased() == "zip" else {
            throw UpdateManifestError.invalidArchive("not a ZIP archive")
        }
        guard isTrusted(archive.url) else {
            throw UpdateManifestError.untrustedLocation(archive.url.absoluteString)
        }
        if let notesURL = manifest.releaseNotesURL, notesURL.scheme?.lowercased() != "https" {
            throw UpdateManifestError.untrustedLocation(notesURL.absoluteString)
        }
        guard manifest.releaseNotes.count <= Self.maximumReleaseNotesLength else {
            throw UpdateManifestError.releaseNotesTooLong
        }
    }

    private func isTrusted(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
            let host = url.host?.lowercased()
        else { return false }
        return archiveHosts.contains(host)
    }

    private struct SchemaHeader: Decodable {
        let schemaVersion: Int
    }
}

enum UpdateManifestCoding {
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
