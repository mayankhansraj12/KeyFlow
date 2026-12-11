import Foundation

public protocol ConfigurationStoring: Sendable {
    func load() async throws -> KeyFlowConfiguration
    func save(_ configuration: KeyFlowConfiguration) async throws

    /// Loads the configuration and describes any recovery or storage warning,
    /// so the application can tell the user what happened.
    func loadReport() async throws -> ConfigurationLoadReport

    /// Moves the current primary file aside and restores the newest decodable
    /// backup. Used when the user explicitly asks to recover.
    func restoreNewestBackup() async throws -> ConfigurationLoadReport

    /// Moves the current primary file aside and stores default settings at
    /// `revision`. Used when the user explicitly asks to start over.
    func resetToDefaults(revision: Int) async throws -> KeyFlowConfiguration

    /// Backups and set-aside files, newest first.
    func listArchives() async -> [ConfigurationArchiveDescriptor]
    /// Sets the current file aside and restores the archive with `id`.
    func restoreArchive(id: String) async throws -> ConfigurationLoadReport
    /// Moves a set-aside file to the Trash.
    func trashArchive(id: String) async throws
    /// Backs up the current file immediately, before a bulk change.
    func backUpNow() async throws
    /// The file behind an archive, for Reveal in Finder.
    func archiveURL(id: String) async -> URL?
}

extension ConfigurationStoring {
    public func loadReport() async throws -> ConfigurationLoadReport {
        ConfigurationLoadReport(configuration: try await load())
    }

    public func restoreNewestBackup() async throws -> ConfigurationLoadReport {
        throw ConfigurationStoreError.noBackupAvailable
    }

    public func resetToDefaults(revision: Int) async throws -> KeyFlowConfiguration {
        let configuration = KeyFlowConfiguration(revision: revision)
        try await save(configuration)
        return configuration
    }

    public func listArchives() async -> [ConfigurationArchiveDescriptor] { [] }

    public func restoreArchive(id _: String) async throws -> ConfigurationLoadReport {
        throw ConfigurationStoreError.noBackupAvailable
    }

    public func trashArchive(id _: String) async throws {
        throw ConfigurationStoreError.noBackupAvailable
    }

    public func backUpNow() async throws {}

    public func archiveURL(id _: String) async -> URL? { nil }
}

public enum ConfigurationStoreError: LocalizedError, Equatable, Sendable {
    /// The primary file could not be decoded and no backup could be decoded.
    case noRecoverableConfiguration
    /// The primary file exists but could not be read (permissions or I/O).
    case unreadableConfiguration
    /// Another KeyFlow process wrote a newer revision after this one loaded.
    case changedByAnotherProcess(storedRevision: Int)
    /// Another process held the configuration lock for too long.
    case storageBusy
    case noBackupAvailable

    public var errorDescription: String? {
        switch self {
        case .noRecoverableConfiguration:
            "The configuration file is damaged and no valid backup is available."
        case .unreadableConfiguration:
            "The configuration file exists but could not be read. Check its permissions."
        case .changedByAnotherProcess:
            "The configuration was changed by another KeyFlow process. Reload it before making more changes."
        case .storageBusy:
            "Another KeyFlow process is writing the configuration. Try again in a moment."
        case .noBackupAvailable:
            "No valid configuration backup is available."
        }
    }
}

/// The outcome of loading the stored configuration. It never contains user
/// content beyond the configuration itself, so it is safe to summarise in
/// diagnostics.
public struct ConfigurationLoadReport: Equatable, Sendable {
    public var configuration: KeyFlowConfiguration
    /// The schema stored on disk before migration, or `nil` when no file existed.
    public var storedSchemaVersion: Int?
    public var recovery: ConfigurationRecovery?
    public var warnings: [ConfigurationStorageWarning]

    public init(
        configuration: KeyFlowConfiguration,
        storedSchemaVersion: Int? = nil,
        recovery: ConfigurationRecovery? = nil,
        warnings: [ConfigurationStorageWarning] = []
    ) {
        self.configuration = configuration
        self.storedSchemaVersion = storedSchemaVersion
        self.recovery = recovery
        self.warnings = warnings
    }
}

public struct ConfigurationRecovery: Equatable, Sendable {
    public enum Reason: String, Equatable, Sendable {
        /// The primary file could not be decoded; it was renamed, not deleted.
        case corruptPrimary
        /// The primary file was missing while backups existed.
        case missingPrimary
        /// The user asked to restore the newest backup.
        case requestedByUser
    }

    public var reason: Reason
    public var restoredRevision: Int
    /// The file name (not path) the previous primary was moved to, if any.
    public var preservedFileName: String?

    public init(reason: Reason, restoredRevision: Int, preservedFileName: String? = nil) {
        self.reason = reason
        self.restoredRevision = restoredRevision
        self.preservedFileName = preservedFileName
    }
}

/// Non-destructive storage problems that did not prevent loading.
public enum ConfigurationStorageWarning: String, Equatable, Sendable {
    /// File or directory permissions could not be restricted to the user.
    case permissionsNotSecured
    /// A migrated or recovered configuration is in use but could not be
    /// written yet; the next save retries.
    case loadedConfigurationNotPersisted
}
