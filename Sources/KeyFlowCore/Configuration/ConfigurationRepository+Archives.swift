import Foundation

/// A stored copy of the configuration: a backup KeyFlow made, or a file it set
/// aside when recovering, resetting, or replacing the configuration.
public struct ConfigurationArchiveDescriptor: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case routine
        case preMigration
        case corrupt
        case replaced
        case reset
    }

    /// The file's path relative to the configuration folder.
    public let id: String
    public let kind: Kind
    public let date: Date
    public let schemaVersion: Int?
    public let revision: Int?
    public let mappingCount: Int?
    public let customGestureCount: Int?
    public let isDecodable: Bool

    public init(
        id: String,
        kind: Kind,
        date: Date,
        schemaVersion: Int?,
        revision: Int?,
        mappingCount: Int?,
        customGestureCount: Int?,
        isDecodable: Bool
    ) {
        self.id = id
        self.kind = kind
        self.date = date
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.mappingCount = mappingCount
        self.customGestureCount = customGestureCount
        self.isDecodable = isDecodable
    }

    /// Set-aside files are the user's to remove; backups are pruned
    /// automatically and stay.
    public var isTrashable: Bool { kind == .corrupt || kind == .replaced || kind == .reset }
}

extension ConfigurationRepository {
    /// Every backup and set-aside file, newest first. Contents are summarized
    /// (counts only) and never returned.
    public func listArchives() async -> [ConfigurationArchiveDescriptor] {
        archiveDescriptors()
    }

    func archiveDescriptors() -> [ConfigurationArchiveDescriptor] {
        var archives: [ConfigurationArchiveDescriptor] = []
        if let entries = try? backupCatalog.entries() {
            for entry in entries where entry.isRecognized {
                archives.append(
                    describe(
                        url: entry.url, id: "Backups/\(entry.url.lastPathComponent)",
                        kind: entry.isMigrationBackup ? .preMigration : .routine, date: entry.modificationDate))
            }
        }
        let directory = fileURL.deletingLastPathComponent()
        let base = fileURL.deletingPathExtension().lastPathComponent + "."
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasPrefix(base) && name.hasSuffix(".json") {
            let rest = name.dropFirst(base.count)
            guard
                let kind = [ConfigurationArchiveDescriptor.Kind.corrupt, .replaced, .reset]
                    .first(where: { rest.hasPrefix($0.rawValue + "-") })
            else { continue }
            let url = directory.appendingPathComponent(name)
            let date =
                (try? fileManager.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
            archives.append(describe(url: url, id: name, kind: kind, date: date))
        }
        return archives.sorted { $0.date > $1.date }
    }

    /// Restores the archive with `id`, setting the current file aside first.
    public func restoreArchive(id: String) async throws -> ConfigurationLoadReport {
        guard let url = resolvedArchiveURL(id: id), let data = try? Data(contentsOf: url),
            let stored = Self.envelope(of: data),
            let configuration = try? ConfigurationMigrator.decode(data, using: decoder)
        else { throw ConfigurationStoreError.noBackupAvailable }
        return try withStorageLock {
            var preserved: String?
            if fileManager.fileExists(atPath: fileURL.path) {
                preserved = try preservePrimary(as: "replaced")
            }
            var restored = configuration
            restored.revision = max(restored.revision, highestKnownRevision + 1)
            try writePrimary(restored)
            highestKnownRevision = restored.revision
            return ConfigurationLoadReport(
                configuration: restored,
                storedSchemaVersion: stored.schemaVersion,
                recovery: ConfigurationRecovery(
                    reason: .requestedByUser,
                    restoredRevision: configuration.revision,
                    preservedFileName: preserved
                )
            )
        }
    }

    /// Moves a set-aside file to the Trash. Backups are refused.
    public func trashArchive(id: String) async throws {
        guard let archive = archiveDescriptors().first(where: { $0.id == id }), archive.isTrashable,
            let url = resolvedArchiveURL(id: id)
        else { throw ConfigurationStoreError.noBackupAvailable }
        try fileManager.trashItem(at: url, resultingItemURL: nil)
    }

    /// Backs up the current file now, ignoring the routine interval.
    public func backUpNow() async throws {
        try withStorageLock {
            guard let data = try? Data(contentsOf: fileURL), let stored = Self.envelope(of: data) else { return }
            try backUpPrimary(revision: stored.revision, schemaVersion: stored.schemaVersion, forced: true)
            try? backupCatalog.prune(routineLimit: backupLimit, migrationLimit: migrationBackupLimit)
        }
    }

    /// The file for an id from `listArchives()`; anything else is refused.
    public func archiveURL(id: String) async -> URL? {
        resolvedArchiveURL(id: id)
    }

    func resolvedArchiveURL(id: String) -> URL? {
        guard !id.contains(".."), archiveDescriptors().contains(where: { $0.id == id }) else { return nil }
        return fileURL.deletingLastPathComponent().appendingPathComponent(id)
    }

    private func describe(url: URL, id: String, kind: ConfigurationArchiveDescriptor.Kind, date: Date)
        -> ConfigurationArchiveDescriptor
    {
        let data = try? Data(contentsOf: url)
        let stored = data.flatMap(Self.envelope(of:))
        let configuration = data.flatMap { try? ConfigurationMigrator.decode($0, using: decoder) }
        return ConfigurationArchiveDescriptor(
            id: id,
            kind: kind,
            date: date,
            schemaVersion: stored?.schemaVersion,
            revision: stored?.revision,
            mappingCount: configuration?.mappings.count,
            customGestureCount: configuration?.gestureSettings.customGestures.count,
            isDecodable: configuration != nil
        )
    }
}
