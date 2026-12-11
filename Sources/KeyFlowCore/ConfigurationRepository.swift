import Foundation

/// Stores the configuration as one JSON document with rotating backups.
///
/// Stored data is never deleted to recover: an undecodable primary file is
/// renamed aside before a backup replaces it, and only decode failures trigger
/// recovery. Housekeeping problems after a successful decode are reported as
/// warnings instead. Writes take an advisory lock and refuse to overwrite a
/// revision written by another KeyFlow process.
public actor ConfigurationRepository: ConfigurationStoring {
    public let fileURL: URL
    public let backupsDirectoryURL: URL
    let fileManager: FileManager
    private let encoder: JSONEncoder
    let decoder: JSONDecoder
    let backupLimit: Int
    let migrationBackupLimit: Int
    private let minimumBackupInterval: TimeInterval
    private let lockTimeout: TimeInterval
    private let now: @Sendable () -> Date
    /// The newest revision this process loaded or wrote. A stored file with a
    /// newer revision was written by another process.
    var highestKnownRevision = -1
    private var lastRoutineBackupAt: Date?

    /// - Parameters:
    ///   - backupLimit: Routine backups to keep.
    ///   - migrationBackupLimit: Pre-migration backups to keep; they are never
    ///     pruned to make room for routine backups.
    ///   - minimumBackupInterval: Routine backups are created at most once per
    ///     interval (and always on the first save of a process), so rapid edits
    ///     cannot rotate every older backup out.
    public init(
        fileURL: URL? = nil,
        fileManager: FileManager = .default,
        backupLimit: Int = 10,
        migrationBackupLimit: Int = 3,
        minimumBackupInterval: TimeInterval = 60,
        lockTimeout: TimeInterval = 2,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.fileManager = fileManager
        self.fileURL = fileURL ?? Self.defaultFileURL(fileManager: fileManager)
        backupsDirectoryURL = self.fileURL
            .deletingLastPathComponent()
            .appendingPathComponent("Backups", isDirectory: true)
        self.backupLimit = max(1, backupLimit)
        self.migrationBackupLimit = max(1, migrationBackupLimit)
        self.minimumBackupInterval = max(0, minimumBackupInterval)
        self.lockTimeout = lockTimeout
        self.now = now
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    /// `~/Library/Application Support/KeyFlow/configuration.json`.
    public static func defaultFileURL(fileManager: FileManager = .default) -> URL {
        let base =
            fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return
            base
            .appendingPathComponent("KeyFlow", isDirectory: true)
            .appendingPathComponent("configuration.json")
    }

    public func load() async throws -> KeyFlowConfiguration {
        try await loadReport().configuration
    }

    public func loadReport() async throws -> ConfigurationLoadReport {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return recoverMissingPrimary()
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            // Unreadable is not corrupt: never replace a file that could not be read.
            throw ConfigurationStoreError.unreadableConfiguration
        }

        let storedSchemaVersion: Int
        let configuration: KeyFlowConfiguration
        do {
            guard let envelope = Self.envelope(of: data) else {
                throw ConfigurationStoreError.noRecoverableConfiguration
            }
            storedSchemaVersion = envelope.schemaVersion
            configuration = try ConfigurationMigrator.decode(data, using: decoder)
        } catch let error as ConfigurationMigrationError {
            throw error
        } catch {
            return try recoverCorruptPrimary()
        }

        var warnings: [ConfigurationStorageWarning] = []
        if storedSchemaVersion < KeyFlowConfiguration.currentSchemaVersion {
            // Re-persisting first writes a schema-specific pre-migration backup.
            do {
                try withStorageLock { try persist(configuration, knownRevision: configuration.revision) }
            } catch {
                warnings.append(.loadedConfigurationNotPersisted)
            }
        } else if !secureExistingStorage() {
            warnings.append(.permissionsNotSecured)
        }
        highestKnownRevision = max(highestKnownRevision, configuration.revision)
        return ConfigurationLoadReport(
            configuration: configuration,
            storedSchemaVersion: storedSchemaVersion,
            warnings: warnings
        )
    }

    public func save(_ configuration: KeyFlowConfiguration) async throws {
        guard configuration.revision > highestKnownRevision else { return }
        try withStorageLock { try persist(configuration, knownRevision: highestKnownRevision) }
    }

    public func restoreNewestBackup() async throws -> ConfigurationLoadReport {
        guard let backup = newestDecodableBackup() else {
            throw ConfigurationStoreError.noBackupAvailable
        }
        return try withStorageLock {
            var preserved: String?
            if fileManager.fileExists(atPath: fileURL.path) {
                preserved = try preservePrimary(as: "replaced")
            }
            var restored = backup.configuration
            restored.revision = max(restored.revision, highestKnownRevision + 1)
            try writePrimary(restored)
            highestKnownRevision = restored.revision
            return ConfigurationLoadReport(
                configuration: restored,
                storedSchemaVersion: backup.storedSchemaVersion,
                recovery: ConfigurationRecovery(
                    reason: .requestedByUser,
                    restoredRevision: backup.configuration.revision,
                    preservedFileName: preserved
                )
            )
        }
    }

    public func resetToDefaults(revision: Int) async throws -> KeyFlowConfiguration {
        try withStorageLock {
            let configuration = KeyFlowConfiguration(revision: max(revision, highestKnownRevision + 1, 0))
            if fileManager.fileExists(atPath: fileURL.path) {
                _ = try preservePrimary(as: "reset")
            }
            try writePrimary(configuration)
            highestKnownRevision = configuration.revision
            return configuration
        }
    }

    // MARK: - Recovery

    private struct DecodedBackup {
        let configuration: KeyFlowConfiguration
        let storedSchemaVersion: Int
    }

    private func recoverMissingPrimary() -> ConfigurationLoadReport {
        guard let backup = newestDecodableBackup() else {
            return ConfigurationLoadReport(configuration: KeyFlowConfiguration())
        }
        return restore(backup, reason: .missingPrimary, preservedFileName: nil)
    }

    private func recoverCorruptPrimary() throws -> ConfigurationLoadReport {
        guard let backup = newestDecodableBackup() else {
            throw ConfigurationStoreError.noRecoverableConfiguration
        }
        let preserved = try withStorageLock { try preservePrimary(as: "corrupt") }
        return restore(backup, reason: .corruptPrimary, preservedFileName: preserved)
    }

    private func restore(
        _ backup: DecodedBackup,
        reason: ConfigurationRecovery.Reason,
        preservedFileName: String?
    ) -> ConfigurationLoadReport {
        var warnings: [ConfigurationStorageWarning] = []
        do {
            try withStorageLock {
                // Recheck under the lock: another process may have written meanwhile.
                guard !fileManager.fileExists(atPath: fileURL.path) else {
                    throw ConfigurationStoreError.changedByAnotherProcess(storedRevision: -1)
                }
                try writePrimary(backup.configuration)
            }
        } catch {
            warnings.append(.loadedConfigurationNotPersisted)
        }
        highestKnownRevision = max(highestKnownRevision, backup.configuration.revision)
        return ConfigurationLoadReport(
            configuration: backup.configuration,
            storedSchemaVersion: backup.storedSchemaVersion,
            recovery: ConfigurationRecovery(
                reason: reason,
                restoredRevision: backup.configuration.revision,
                preservedFileName: preservedFileName
            ),
            warnings: warnings
        )
    }

    private func newestDecodableBackup() -> DecodedBackup? {
        guard let entries = try? backupCatalog.entries() else { return nil }
        for entry in entries {
            guard let data = try? Data(contentsOf: entry.url),
                let envelope = Self.envelope(of: data),
                let configuration = try? ConfigurationMigrator.decode(data, using: decoder)
            else { continue }
            return DecodedBackup(configuration: configuration, storedSchemaVersion: envelope.schemaVersion)
        }
        return nil
    }

    /// Renames the primary file to `configuration.<kind>-<UTC timestamp>.json`.
    func preservePrimary(as kind: String) throws -> String {
        let directory = fileURL.deletingLastPathComponent()
        let base = "\(fileURL.deletingPathExtension().lastPathComponent).\(kind)-\(Self.timestamp(now()))"
        var destination = directory.appendingPathComponent("\(base).json")
        var suffix = 2
        while fileManager.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent("\(base)-\(suffix).json")
            suffix += 1
        }
        try fileManager.moveItem(at: fileURL, to: destination)
        try? setPrivateFilePermissions(at: destination)
        return destination.lastPathComponent
    }

    // MARK: - Writing

    private enum StoredState {
        case missing
        case unreadable
        case undecodable
        case stored(revision: Int, schemaVersion: Int)
    }

    /// Must be called while holding the storage lock.
    private func persist(_ configuration: KeyFlowConfiguration, knownRevision: Int) throws {
        switch storedState() {
        case .missing:
            break
        case .unreadable:
            throw ConfigurationStoreError.unreadableConfiguration
        case .undecodable:
            _ = try preservePrimary(as: "corrupt")
        case let .stored(revision, schemaVersion):
            guard revision <= knownRevision, schemaVersion <= KeyFlowConfiguration.currentSchemaVersion else {
                throw ConfigurationStoreError.changedByAnotherProcess(storedRevision: revision)
            }
            try backUpPrimary(revision: revision, schemaVersion: schemaVersion)
        }
        try writePrimary(configuration)
        highestKnownRevision = max(highestKnownRevision, configuration.revision)
        // The new primary is already safe; a pruning failure only leaves extra backups.
        try? backupCatalog.prune(routineLimit: backupLimit, migrationLimit: migrationBackupLimit)
    }

    private func storedState() -> StoredState {
        guard fileManager.fileExists(atPath: fileURL.path) else { return .missing }
        guard let data = try? Data(contentsOf: fileURL) else { return .unreadable }
        guard let envelope = Self.envelope(of: data) else { return .undecodable }
        return .stored(revision: envelope.revision, schemaVersion: envelope.schemaVersion)
    }

    /// `forced` skips the routine interval, for bulk changes such as imports.
    func backUpPrimary(revision: Int, schemaVersion: Int, forced: Bool = false) throws {
        let migratedFromSchema = schemaVersion < KeyFlowConfiguration.currentSchemaVersion ? schemaVersion : nil
        if !forced, migratedFromSchema == nil, let lastRoutineBackupAt {
            let elapsed = now().timeIntervalSince(lastRoutineBackupAt)
            guard elapsed < 0 || elapsed >= minimumBackupInterval else { return }
        }
        try createPrivateDirectory(at: backupsDirectoryURL)
        let catalog = backupCatalog
        var sequence = catalog.nextSequence(after: (try? catalog.entries()) ?? [])
        var destination: URL
        repeat {
            destination = backupsDirectoryURL.appendingPathComponent(
                ConfigurationBackupCatalog.fileName(
                    sequence: sequence,
                    revision: revision,
                    migratedFromSchema: migratedFromSchema
                )
            )
            sequence += 1
        } while fileManager.fileExists(atPath: destination.path)
        try fileManager.copyItem(at: fileURL, to: destination)
        try? setPrivateFilePermissions(at: destination)
        if migratedFromSchema == nil {
            lastRoutineBackupAt = now()
        }
    }

    /// Must be called while holding the storage lock.
    func writePrimary(_ configuration: KeyFlowConfiguration) throws {
        var current = configuration
        current.schemaVersion = KeyFlowConfiguration.currentSchemaVersion
        let data = try encoder.encode(current)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        try? setPrivateFilePermissions(at: fileURL)
    }

    // MARK: - Storage helpers

    var backupCatalog: ConfigurationBackupCatalog {
        ConfigurationBackupCatalog(directoryURL: backupsDirectoryURL, fileManager: fileManager)
    }

    func withStorageLock<T>(_ body: () throws -> T) throws -> T {
        let directory = fileURL.deletingLastPathComponent()
        try createPrivateDirectory(at: directory)
        let lockURL = directory.appendingPathComponent(".\(fileURL.lastPathComponent).lock")
        return try ConfigurationFileLock.withExclusiveLock(at: lockURL, timeout: lockTimeout, body)
    }

    /// Restricts existing storage to the user. Returns `false` if any step failed;
    /// a failure never invalidates an already decoded configuration.
    private func secureExistingStorage() -> Bool {
        var secured = true
        let directory = fileURL.deletingLastPathComponent()
        do {
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try setPrivateFilePermissions(at: fileURL)
        } catch {
            secured = false
        }
        guard fileManager.fileExists(atPath: backupsDirectoryURL.path) else { return secured }
        do {
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backupsDirectoryURL.path)
            for backup in try backupCatalog.entries() {
                try setPrivateFilePermissions(at: backup.url)
            }
        } catch {
            secured = false
        }
        return secured
    }

    private func createPrivateDirectory(at url: URL) throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    private func setPrivateFilePermissions(at url: URL) throws {
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    struct StoredEnvelope {
        let schemaVersion: Int
        let revision: Int
    }

    static func envelope(of data: Data) -> StoredEnvelope? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let schemaVersion = object["schemaVersion"] as? Int,
            let revision = object["revision"] as? Int
        else { return nil }
        return StoredEnvelope(schemaVersion: schemaVersion, revision: revision)
    }

    private static func timestamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d%02d%02dT%02d%02d%02dZ",
            parts.year ?? 0,
            parts.month ?? 0,
            parts.day ?? 0,
            parts.hour ?? 0,
            parts.minute ?? 0,
            parts.second ?? 0
        )
    }
}
