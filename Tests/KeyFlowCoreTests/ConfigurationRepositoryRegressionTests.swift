import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Configuration repository recovery and safety")
struct ConfigurationRepositoryRegressionTests {
    @Test("A corrupt primary is renamed aside, never deleted, and the recovery is reported")
    func corruptPrimaryIsPreserved() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let writer = ConfigurationRepository(fileURL: fixture.fileURL, minimumBackupInterval: 0)
        try await writer.save(.init(revision: 1, mappings: [Mapping(name: "Backed up")]))
        try await writer.save(.init(revision: 2, mappings: [Mapping(name: "Current")]))
        let corrupt = Data("{ not json".utf8)
        try corrupt.write(to: fixture.fileURL)

        let report = try await ConfigurationRepository(fileURL: fixture.fileURL).loadReport()

        #expect(report.configuration.mappings.first?.name == "Backed up")
        let recovery = try #require(report.recovery)
        #expect(recovery.reason == .corruptPrimary)
        #expect(recovery.restoredRevision == 1)
        let preservedName = try #require(recovery.preservedFileName)
        #expect(preservedName.hasPrefix("configuration.corrupt-"))
        let preservedURL = fixture.directory.appendingPathComponent(preservedName)
        #expect(try Data(contentsOf: preservedURL) == corrupt)
        #expect(try fixture.permissions(of: preservedURL) == 0o600)
        #expect(try await ConfigurationRepository(fileURL: fixture.fileURL).load().revision == 1)
    }

    @Test("A corrupt primary without any valid backup is left in place")
    func corruptPrimaryWithoutBackupIsKept() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let corrupt = Data("{\"schemaVersion\": 24, \"revision\": 3, \"mappings\": 7}".utf8)
        try corrupt.write(to: fixture.fileURL)

        await #expect(throws: ConfigurationStoreError.noRecoverableConfiguration) {
            _ = try await ConfigurationRepository(fileURL: fixture.fileURL).load()
        }
        #expect(try Data(contentsOf: fixture.fileURL) == corrupt)
        #expect(try fixture.preservedFileNames().isEmpty)
    }

    @Test("Permission hardening failures after a successful decode never trigger recovery")
    func hardeningFailureDoesNotRecover() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let writer = ConfigurationRepository(fileURL: fixture.fileURL, minimumBackupInterval: 0)
        try await writer.save(.init(revision: 1, mappings: [Mapping(name: "Older")]))
        try await writer.save(.init(revision: 2, mappings: [Mapping(name: "Newest")]))
        let reader = ConfigurationRepository(
            fileURL: fixture.fileURL,
            fileManager: ConfigurationFailingFileManager(failure: .setAttributes)
        )

        let report = try await reader.loadReport()

        #expect(report.configuration.revision == 2)
        #expect(report.configuration.mappings.first?.name == "Newest")
        #expect(report.recovery == nil)
        #expect(report.warnings == [.permissionsNotSecured])
        #expect(try fixture.preservedFileNames().isEmpty)
    }

    @Test("A failed pre-migration backup keeps the old file and uses the migrated configuration")
    func migrationBackupFailureDoesNotRecover() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        try fixture.writeSchemaSeventeen(revision: 41)
        let original = try Data(contentsOf: fixture.fileURL)
        let reader = ConfigurationRepository(
            fileURL: fixture.fileURL,
            fileManager: ConfigurationFailingFileManager(failure: .copy)
        )

        let report = try await reader.loadReport()

        #expect(report.configuration.revision == 41)
        #expect(report.configuration.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(report.storedSchemaVersion == 17)
        #expect(report.recovery == nil)
        #expect(report.warnings == [.loadedConfigurationNotPersisted])
        #expect(try Data(contentsOf: fixture.fileURL) == original)
    }

    @Test("An unreadable primary is reported, not replaced by a backup")
    func unreadablePrimaryIsNotRecovered() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let writer = ConfigurationRepository(fileURL: fixture.fileURL, minimumBackupInterval: 0)
        try await writer.save(.init(revision: 1))
        try await writer.save(.init(revision: 2))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: fixture.fileURL.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fixture.fileURL.path)
        }

        await #expect(throws: ConfigurationStoreError.unreadableConfiguration) {
            _ = try await ConfigurationRepository(fileURL: fixture.fileURL).load()
        }
        #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path))
        #expect(try fixture.preservedFileNames().isEmpty)
    }

    @Test("A missing primary is recovered from the newest backup and reported")
    func missingPrimaryRecoversFromBackup() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let writer = ConfigurationRepository(fileURL: fixture.fileURL, minimumBackupInterval: 0)
        try await writer.save(.init(revision: 6, mappings: [Mapping(name: "Backed up")]))
        try await writer.save(.init(revision: 7, mappings: [Mapping(name: "Lost")]))
        try FileManager.default.removeItem(at: fixture.fileURL)

        let report = try await ConfigurationRepository(fileURL: fixture.fileURL).loadReport()

        #expect(report.recovery?.reason == .missingPrimary)
        #expect(report.recovery?.restoredRevision == 6)
        #expect(report.configuration.mappings.first?.name == "Backed up")
        #expect(try await ConfigurationRepository(fileURL: fixture.fileURL).load().revision == 6)
    }

    @Test("A fresh installation without backups loads defaults without a recovery notice")
    func freshInstallationLoadsDefaults() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }

        let report = try await ConfigurationRepository(fileURL: fixture.fileURL).loadReport()

        #expect(report.configuration == KeyFlowConfiguration())
        #expect(report.recovery == nil)
        #expect(report.storedSchemaVersion == nil)
    }

    @Test("Backups are ordered by sequence, so stale high-revision backups cannot outrank new ones")
    func backupsOrderBySequenceAfterRevisionReset() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        try FileManager.default.createDirectory(at: fixture.backupsURL, withIntermediateDirectories: true)
        let stale = KeyFlowConfiguration(revision: 90, mappings: [Mapping(name: "Stale")])
        try JSONEncoder.iso8601.encode(stale).write(
            to: fixture.backupsURL.appendingPathComponent("configuration-r0000000090.json")
        )
        let repository = ConfigurationRepository(fileURL: fixture.fileURL, backupLimit: 2, minimumBackupInterval: 0)
        for revision in 1...4 {
            try await repository.save(.init(revision: revision, mappings: [Mapping(name: "New \(revision)")]))
        }

        let names = try fixture.backupFileNames()
        #expect(names.count == 2)
        #expect(names.allSatisfy { !$0.contains("r0000000090") })
        #expect(names.contains { $0.hasSuffix("-r0000000003.json") })

        try Data("corrupt".utf8).write(to: fixture.fileURL)
        let recovered = try await ConfigurationRepository(fileURL: fixture.fileURL).load()
        #expect(recovered.revision == 3)
        #expect(recovered.mappings.first?.name == "New 3")
    }

    @Test("Pre-migration backups have distinct names and survive routine pruning")
    func migrationBackupSurvivesPruning() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        try fixture.writeSchemaSeventeen(revision: 41)
        let repository = ConfigurationRepository(fileURL: fixture.fileURL, backupLimit: 1, minimumBackupInterval: 0)

        let loaded = try await repository.load()
        for revision in 42...47 {
            try await repository.save(.init(revision: revision, mappings: loaded.mappings))
        }

        let names = try fixture.backupFileNames()
        let migrationName = try #require(names.first { $0.hasSuffix("-r0000000041-schema17.json") })
        let migrationBackup =
            try JSONSerialization.jsonObject(
                with: Data(contentsOf: fixture.backupsURL.appendingPathComponent(migrationName))
            ) as? [String: Any]
        #expect(migrationBackup?["schemaVersion"] as? Int == 17)
        #expect(names.filter { !$0.contains("-schema") }.count == 1)
        #expect(names.contains { $0.hasSuffix("-r0000000046.json") })
    }

    @Test("Rapid saves create at most one routine backup per interval")
    func backupsAreRateLimited() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let clock = ConfigurationTestClock()
        let repository = ConfigurationRepository(
            fileURL: fixture.fileURL,
            minimumBackupInterval: 60,
            now: { clock.now }
        )

        for revision in 1...30 {
            try await repository.save(.init(revision: revision))
            clock.advance(by: 0.05)
        }
        #expect(try fixture.backupFileNames().count == 1)

        clock.advance(by: 61)
        try await repository.save(.init(revision: 31))
        #expect(try fixture.backupFileNames().count == 2)
        #expect(try await ConfigurationRepository(fileURL: fixture.fileURL).load().revision == 31)
    }

    @Test("A revision written by another process is never overwritten")
    func externalRevisionIsNotOverwritten() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        try await ConfigurationRepository(fileURL: fixture.fileURL).save(.init(revision: 5))
        let first = ConfigurationRepository(fileURL: fixture.fileURL)
        let second = ConfigurationRepository(fileURL: fixture.fileURL)
        _ = try await first.load()
        _ = try await second.load()

        try await second.save(.init(revision: 6, mappings: [Mapping(name: "Second process")]))

        await #expect(throws: ConfigurationStoreError.changedByAnotherProcess(storedRevision: 6)) {
            try await first.save(.init(revision: 6, mappings: [Mapping(name: "First process")]))
        }
        await #expect(throws: ConfigurationStoreError.changedByAnotherProcess(storedRevision: 6)) {
            try await first.save(.init(revision: 9, mappings: [Mapping(name: "First process")]))
        }
        let stored = try await ConfigurationRepository(fileURL: fixture.fileURL).load()
        #expect(stored.mappings.first?.name == "Second process")

        _ = try await first.load()
        try await first.save(.init(revision: 7, mappings: [Mapping(name: "After reload")]))
        #expect(try await ConfigurationRepository(fileURL: fixture.fileURL).load().revision == 7)
    }

    @Test("Writes wait for the advisory lock held by another writer")
    func writesHonorTheAdvisoryLock() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let lockURL = fixture.directory.appendingPathComponent(".configuration.json.lock")
        let descriptor = open(lockURL.path, O_RDWR | O_CREAT, 0o600)
        #expect(descriptor >= 0)
        #expect(flock(descriptor, LOCK_EX | LOCK_NB) == 0)
        let repository = ConfigurationRepository(fileURL: fixture.fileURL, lockTimeout: 0.05)

        await #expect(throws: ConfigurationStoreError.storageBusy) {
            try await repository.save(.init(revision: 1))
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))

        flock(descriptor, LOCK_UN)
        close(descriptor)
        try await repository.save(.init(revision: 1))
        #expect(try await ConfigurationRepository(fileURL: fixture.fileURL).load().revision == 1)
    }

    @Test("Restoring a backup and resetting keep the replaced file and advance the revision")
    func restoreAndResetPreserveThePrimary() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let repository = ConfigurationRepository(fileURL: fixture.fileURL, minimumBackupInterval: 0)
        for revision in 1...3 {
            try await repository.save(.init(revision: revision, mappings: [Mapping(name: "Revision \(revision)")]))
        }

        let restored = try await repository.restoreNewestBackup()

        #expect(restored.recovery?.reason == .requestedByUser)
        #expect(restored.recovery?.restoredRevision == 2)
        #expect(restored.configuration.mappings.first?.name == "Revision 2")
        #expect(restored.configuration.revision == 4)
        let replaced = try #require(restored.recovery?.preservedFileName)
        #expect(replaced.hasPrefix("configuration.replaced-"))
        let replacedConfiguration = try JSONDecoder.iso8601.decode(
            KeyFlowConfiguration.self,
            from: Data(contentsOf: fixture.directory.appendingPathComponent(replaced))
        )
        #expect(replacedConfiguration.revision == 3)

        let reset = try await repository.resetToDefaults(revision: 1)

        #expect(reset.revision == 5)
        #expect(reset.mappings.isEmpty)
        #expect(try fixture.preservedFileNames().contains { $0.hasPrefix("configuration.reset-") })
        #expect(try await ConfigurationRepository(fileURL: fixture.fileURL).load() == reset)
    }
}

struct ConfigurationStorageFixture {
    let directory: URL
    let fileURL: URL
    var backupsURL: URL { directory.appendingPathComponent("Backups") }

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        fileURL = directory.appendingPathComponent("configuration.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    func writeSchemaSeventeen(revision: Int) throws {
        try Data("{\"schemaVersion\": 17, \"revision\": \(revision), \"mappings\": []}".utf8).write(to: fileURL)
    }

    func backupFileNames() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: backupsURL.path).filter { $0.hasSuffix(".json") }
    }

    /// Primary files renamed aside by recovery, restore or reset.
    func preservedFileNames() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).filter {
            $0.hasPrefix("configuration.") && $0 != "configuration.json"
        }
    }

    func permissions(of url: URL) throws -> Int {
        let mode = try #require(
            FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        )
        return mode.intValue & 0o777
    }
}

/// Injects one storage failure without touching any real configuration path.
final class ConfigurationFailingFileManager: FileManager, @unchecked Sendable {
    enum Failure {
        case setAttributes
        case copy
    }

    private let failure: Failure

    init(failure: Failure) {
        self.failure = failure
        super.init()
    }

    override func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws {
        guard failure != .setAttributes else { throw CocoaError(.fileWriteNoPermission) }
        try super.setAttributes(attributes, ofItemAtPath: path)
    }

    override func copyItem(at srcURL: URL, to dstURL: URL) throws {
        guard failure != .copy else { throw CocoaError(.fileWriteOutOfSpace) }
        try super.copyItem(at: srcURL, to: dstURL)
    }
}

final class ConfigurationTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_800_000_000)

    var now: Date { lock.withLock { current } }

    func advance(by interval: TimeInterval) {
        lock.withLock { current += interval }
    }
}

extension JSONDecoder {
    fileprivate static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

extension JSONEncoder {
    fileprivate static var iso8601: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
