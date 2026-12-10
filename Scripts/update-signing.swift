// Ed25519 update-signing tool for KeyFlow's in-app updater.
//
//   swift Scripts/update-signing.swift generate-key <private-key-file>
//       Creates a new key (base64 raw 32 bytes, mode 0600) and prints its
//       public key. Refuses to overwrite an existing file.
//   swift Scripts/update-signing.swift public-key
//       Prints the public key of the signing key.
//   swift Scripts/update-signing.swift sign-manifest --archive <zip> --version <x.y.z>
//       --build <n> --minimum-system <x.y> --archive-url <https url>
//       --notes-file <md> --notes-url <https url> --trusted-keys <plist> --output <json>
//       Writes KeyFlow-update.json for the archive. Fails unless the signing
//       key's public key is listed in the app's KeyFlowUpdatePublicKeys.
//
// The signing key is read from KEYFLOW_UPDATE_SIGNING_KEY (base64), or from
// the file named by KEYFLOW_UPDATE_SIGNING_KEY_FILE. It is never printed.
//
// The manifest format must match Sources/KeyFlowCore/Updates/UpdateManifest.swift:
// the payload is sorted-key JSON with ISO 8601 dates, and the signature covers
// the payload bytes exactly.

import CryptoKit
import Foundation

struct Manifest: Codable {
    struct Archive: Codable {
        var url: URL
        var size: Int
        var sha256: String
    }

    var schemaVersion = 1
    var bundleIdentifier: String
    var version: String
    var build: Int
    var minimumSystemVersion: String
    var publishedAt: Date
    var archive: Archive
    var releaseNotes: String
    var releaseNotesURL: URL?
}

struct Envelope: Codable {
    var format = "keyflow-update-manifest-v1"
    var payload: String
    var signature: String
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("update-signing: \(message)\n".utf8))
    exit(1)
}

func signingKey() -> Curve25519.Signing.PrivateKey {
    let environment = ProcessInfo.processInfo.environment
    var encoded = environment["KEYFLOW_UPDATE_SIGNING_KEY"] ?? ""
    if encoded.isEmpty, let path = environment["KEYFLOW_UPDATE_SIGNING_KEY_FILE"], !path.isEmpty {
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            fail("cannot read the signing key file")
        }
        encoded = contents
    }
    encoded = encoded.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !encoded.isEmpty else {
        fail("set KEYFLOW_UPDATE_SIGNING_KEY or KEYFLOW_UPDATE_SIGNING_KEY_FILE")
    }
    guard let raw = Data(base64Encoded: encoded), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    else { fail("the signing key is not a base64 raw Ed25519 key") }
    return key
}

func options(_ arguments: ArraySlice<String>) -> [String: String] {
    var result: [String: String] = [:]
    var iterator = arguments.makeIterator()
    while let name = iterator.next() {
        guard name.hasPrefix("--"), let value = iterator.next() else { fail("expected --name value pairs") }
        result[String(name.dropFirst(2))] = value
    }
    return result
}

func required(_ options: [String: String], _ name: String) -> String {
    guard let value = options[name], !value.isEmpty else { fail("missing --\(name)") }
    return value
}

func httpsURL(_ string: String, _ name: String) -> URL {
    guard let url = URL(string: string), url.scheme == "https", url.host != nil else {
        fail("--\(name) must be an https URL")
    }
    return url
}

func sha256(of url: URL) -> (size: Int, digest: String) {
    guard let handle = try? FileHandle(forReadingFrom: url) else { fail("cannot read \(url.path)") }
    defer { try? handle.close() }
    var hasher = SHA256()
    var size = 0
    while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
        hasher.update(data: chunk)
        size += chunk.count
    }
    return (size, hasher.finalize().map { String(format: "%02x", $0) }.joined())
}

/// Markdown headings become bold lines: the update window renders inline
/// Markdown only.
func releaseNotes(from path: String) -> String {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("cannot read \(path)") }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
        let level = line.prefix(while: { $0 == "#" }).count
        let heading = line.dropFirst(level)
        guard (1...6).contains(level), heading.first == " " else { return String(line) }
        let title = heading.trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? String(line) : "**\(title)**"
    }
    let notes = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    guard notes.count <= 20_000 else { fail("release notes exceed 20000 characters") }
    return notes
}

func trustedKeys(plist path: String) -> [String] {
    guard let data = FileManager.default.contents(atPath: path),
        let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
        let keys = info["KeyFlowUpdatePublicKeys"] as? [String]
    else { fail("\(path) has no KeyFlowUpdatePublicKeys array") }
    return keys
}

let arguments = CommandLine.arguments.dropFirst()
switch arguments.first {
case "generate-key":
    guard arguments.count == 2, let path = arguments.last else { fail("usage: generate-key <private-key-file>") }
    guard !FileManager.default.fileExists(atPath: path) else { fail("\(path) already exists; not overwriting") }
    let key = Curve25519.Signing.PrivateKey()
    let created = FileManager.default.createFile(
        atPath: path,
        contents: Data((key.rawRepresentation.base64EncodedString() + "\n").utf8),
        attributes: [.posixPermissions: 0o600]
    )
    guard created else { fail("cannot write \(path)") }
    print(key.publicKey.rawRepresentation.base64EncodedString())

case "public-key":
    print(signingKey().publicKey.rawRepresentation.base64EncodedString())

case "sign-manifest":
    let options = options(arguments.dropFirst())
    let key = signingKey()
    let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
    guard trustedKeys(plist: required(options, "trusted-keys")).contains(publicKey) else {
        fail("the signing key is not listed in KeyFlowUpdatePublicKeys; installed apps would reject this release")
    }
    let archiveURL = URL(fileURLWithPath: required(options, "archive"))
    let (size, digest) = sha256(of: archiveURL)
    guard let build = Int(required(options, "build")), build > 0 else { fail("--build must be a positive integer") }
    let manifest = Manifest(
        bundleIdentifier: options["bundle-identifier"] ?? "app.keyflow.desktop",
        version: required(options, "version"),
        build: build,
        minimumSystemVersion: required(options, "minimum-system"),
        publishedAt: Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down)),
        archive: .init(url: httpsURL(required(options, "archive-url"), "archive-url"), size: size, sha256: digest),
        releaseNotes: releaseNotes(from: required(options, "notes-file")),
        releaseNotesURL: httpsURL(required(options, "notes-url"), "notes-url")
    )
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    guard let payload = try? encoder.encode(manifest), let signature = try? key.signature(for: payload) else {
        fail("could not encode or sign the manifest")
    }
    guard key.publicKey.isValidSignature(signature, for: payload) else { fail("self-verification failed") }
    let envelope = Envelope(payload: payload.base64EncodedString(), signature: signature.base64EncodedString())
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    guard let output = try? encoder.encode(envelope) else { fail("could not encode the envelope") }
    do {
        try output.write(to: URL(fileURLWithPath: required(options, "output")))
    } catch {
        fail("cannot write --output: \(error.localizedDescription)")
    }
    print("Signed \(archiveURL.lastPathComponent): \(size) bytes, sha256 \(digest)")

default:
    fail("usage: update-signing.swift generate-key <file> | public-key | sign-manifest --archive … (see header)")
}
