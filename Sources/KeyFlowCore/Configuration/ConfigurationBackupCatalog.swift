import Foundation

/// Names, orders and prunes configuration backups.
///
/// Every backup carries a monotonic sequence number, so ordering never depends
/// on the configuration revision (which restarts after a reset) or on the wall
/// clock. Pre-migration backups are named with their stored schema and are
/// retained separately from routine backups so frequent saves cannot rotate out
/// the only copy a previous KeyFlow version can read.
struct ConfigurationBackupCatalog {
    struct Entry: Equatable {
        let url: URL
        /// Zero for backups written before sequence numbers existed.
        let sequence: Int
        let revision: Int?
        /// The schema a pre-migration backup was stored with.
        let migratedFromSchema: Int?
        let modificationDate: Date
        /// Only files KeyFlow named are ever pruned.
        let isRecognized: Bool

        var isMigrationBackup: Bool { migratedFromSchema != nil }
    }

    let directoryURL: URL
    let fileManager: FileManager

    static func fileName(sequence: Int, revision: Int, migratedFromSchema: Int?) -> String {
        let base = String(format: "configuration-s%010d-r%010d", sequence, max(revision, 0))
        guard let migratedFromSchema else { return base + ".json" }
        return base + "-schema\(migratedFromSchema).json"
    }

    /// All JSON backups, newest first.
    func entries() throws -> [Entry] {
        guard fileManager.fileExists(atPath: directoryURL.path) else { return [] }
        return try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension == "json" }
        .map(entry(for:))
        .sorted(by: Self.isNewer)
    }

    func nextSequence(after entries: [Entry]) -> Int {
        (entries.map(\.sequence).max() ?? 0) + 1
    }

    /// Keeps the newest `routineLimit` routine backups and the newest
    /// `migrationLimit` pre-migration backups. Unrecognized files are kept.
    func prune(routineLimit: Int, migrationLimit: Int) throws {
        let recognized = try entries().filter(\.isRecognized)
        let expiredRoutine = recognized.filter { !$0.isMigrationBackup }.dropFirst(routineLimit)
        let expiredMigration = recognized.filter(\.isMigrationBackup).dropFirst(migrationLimit)
        for expired in expiredRoutine + expiredMigration {
            try fileManager.removeItem(at: expired.url)
        }
    }

    private func entry(for url: URL) -> Entry {
        let modificationDate =
            (try? fileManager.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
        let name = url.deletingPathExtension().lastPathComponent
        let prefix = "configuration-"
        guard name.hasPrefix(prefix) else {
            return Entry(
                url: url,
                sequence: 0,
                revision: nil,
                migratedFromSchema: nil,
                modificationDate: modificationDate,
                isRecognized: false
            )
        }
        let components = name.dropFirst(prefix.count).split(separator: "-").map(String.init)
        if components.count == 1, let revision = Self.number(components[0], prefix: "r") {
            // Legacy backups did not distinguish pre-migration copies, so the
            // stored schema decides whether one is protected from pruning.
            let storedSchema = legacySchemaVersion(at: url)
            return Entry(
                url: url,
                sequence: 0,
                revision: revision,
                migratedFromSchema: storedSchema.flatMap {
                    $0 < KeyFlowConfiguration.currentSchemaVersion ? $0 : nil
                },
                modificationDate: modificationDate,
                isRecognized: true
            )
        }
        guard (2...3).contains(components.count),
            let sequence = Self.number(components[0], prefix: "s"),
            let revision = Self.number(components[1], prefix: "r")
        else {
            return Entry(
                url: url,
                sequence: 0,
                revision: nil,
                migratedFromSchema: nil,
                modificationDate: modificationDate,
                isRecognized: false
            )
        }
        let migratedFromSchema = components.count == 3 ? Self.number(components[2], prefix: "schema") : nil
        return Entry(
            url: url,
            sequence: sequence,
            revision: revision,
            migratedFromSchema: migratedFromSchema,
            modificationDate: modificationDate,
            isRecognized: components.count == 2 || migratedFromSchema != nil
        )
    }

    private func legacySchemaVersion(at url: URL) -> Int? {
        guard let data = try? Data(contentsOf: url),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object["schemaVersion"] as? Int
    }

    private static func number(_ component: String, prefix: String) -> Int? {
        guard component.hasPrefix(prefix) else { return nil }
        return Int(component.dropFirst(prefix.count))
    }

    private static func isNewer(_ lhs: Entry, _ rhs: Entry) -> Bool {
        if lhs.sequence != rhs.sequence { return lhs.sequence > rhs.sequence }
        if lhs.modificationDate != rhs.modificationDate { return lhs.modificationDate > rhs.modificationDate }
        return lhs.url.lastPathComponent > rhs.url.lastPathComponent
    }
}
