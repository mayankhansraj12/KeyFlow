import Foundation
import KeyFlowCore

enum ConfigurationPersistenceError: LocalizedError, Equatable {
    case readOnly

    var errorDescription: String? {
        "KeyFlow can't save changes until its configuration problem is resolved. "
            + "Use the options at the top of the KeyFlow window."
    }
}

/// The application's single path to configuration storage.
///
/// Edits are coalesced so a continuous control writes once per interval with
/// the latest state; every write is serialized in order; and all writes are
/// refused while the configuration is read-only after a failed load. Studio
/// and calibration saves use `save(_:)` through the same path.
@MainActor
final class ConfigurationPersistence: ConfigurationStoring {
    enum SaveOutcome: Equatable {
        case none
        case succeeded
        case failed(category: String)
    }

    enum LoadOutcome: Equatable {
        case notLoaded
        case loaded(ConfigurationLoadReport)
        case failed(category: String)
    }

    private let store: any ConfigurationStoring
    /// `nil` writes every committed revision immediately, in order.
    private let coalescingDelay: Duration?
    private var pendingConfiguration: KeyFlowConfiguration?
    private var coalescingTask: Task<Void, Never>?
    private var tail: Task<Result<Void, any Error>, Never>?
    private var inFlightWrites = 0

    /// When set, every write is refused.
    var isReadOnly = false
    private(set) var lastSaveOutcome: SaveOutcome = .none
    private(set) var lastLoadOutcome: LoadOutcome = .notLoaded
    /// Called after every successful write with the stored configuration.
    var onSaved: (@MainActor (KeyFlowConfiguration) -> Void)?
    /// Called after every failed write; `scheduled` is false for `save(_:)`,
    /// whose caller receives the error itself.
    var onSaveFailed: (@MainActor (any Error, _ scheduled: Bool) -> Void)?

    init(store: any ConfigurationStoring, coalescingDelay: Duration?) {
        self.store = store
        self.coalescingDelay = coalescingDelay
    }

    var hasPendingWrites: Bool { pendingConfiguration != nil || inFlightWrites > 0 }

    func load() async throws -> KeyFlowConfiguration {
        try await loadReport().configuration
    }

    func loadReport() async throws -> ConfigurationLoadReport {
        do {
            let report = try await store.loadReport()
            lastLoadOutcome = .loaded(report)
            return report
        } catch {
            lastLoadOutcome = .failed(category: Self.category(of: error))
            throw error
        }
    }

    /// Bypasses the read-only gate: restoring is a way out of that state.
    func restoreNewestBackup() async throws -> ConfigurationLoadReport {
        discardPendingWrite()
        await flush()
        let report = try await store.restoreNewestBackup()
        lastLoadOutcome = .loaded(report)
        return report
    }

    /// Bypasses the read-only gate: resetting is a way out of that state.
    func resetToDefaults(revision: Int) async throws -> KeyFlowConfiguration {
        discardPendingWrite()
        await flush()
        let configuration = try await store.resetToDefaults(revision: revision)
        lastLoadOutcome = .loaded(ConfigurationLoadReport(configuration: configuration))
        return configuration
    }

    func listArchives() async -> [ConfigurationArchiveDescriptor] {
        await store.listArchives()
    }

    /// Like `restoreNewestBackup`, a way out of the read-only state.
    func restoreArchive(id: String) async throws -> ConfigurationLoadReport {
        discardPendingWrite()
        await flush()
        let report = try await store.restoreArchive(id: id)
        lastLoadOutcome = .loaded(report)
        return report
    }

    func trashArchive(id: String) async throws {
        try await store.trashArchive(id: id)
    }

    /// Writes any pending edit first, so the backup holds the latest settings.
    func backUpNow() async throws {
        await flush()
        try await store.backUpNow()
    }

    func archiveURL(id: String) async -> URL? {
        await store.archiveURL(id: id)
    }

    /// Writes `configuration` now, superseding any older coalesced edit.
    func save(_ configuration: KeyFlowConfiguration) async throws {
        guard !isReadOnly else { throw ConfigurationPersistenceError.readOnly }
        if let pendingConfiguration, pendingConfiguration.revision <= configuration.revision {
            discardPendingWrite()
        }
        try await enqueue(configuration, scheduled: false).value.get()
    }

    /// Records a committed edit; it is written after the coalescing delay.
    func schedule(_ configuration: KeyFlowConfiguration) {
        guard !isReadOnly else { return }
        guard let coalescingDelay else {
            _ = enqueue(configuration, scheduled: true)
            return
        }
        pendingConfiguration = configuration
        guard coalescingTask == nil else { return }
        coalescingTask = Task { [weak self] in
            try? await Task.sleep(for: coalescingDelay)
            guard !Task.isCancelled else { return }
            self?.writePendingConfiguration()
        }
    }

    /// Writes any coalesced edit immediately and waits for every queued write.
    func flush() async {
        writePendingConfiguration()
        _ = await tail?.value
    }

    /// Drops a coalesced edit that has not been written, e.g. before reloading.
    func discardPendingWrite() {
        coalescingTask?.cancel()
        coalescingTask = nil
        pendingConfiguration = nil
    }

    private func writePendingConfiguration() {
        coalescingTask?.cancel()
        coalescingTask = nil
        guard !isReadOnly, let configuration = pendingConfiguration else { return }
        pendingConfiguration = nil
        _ = enqueue(configuration, scheduled: true)
    }

    private func enqueue(
        _ configuration: KeyFlowConfiguration,
        scheduled: Bool
    ) -> Task<Result<Void, any Error>, Never> {
        let previous = tail
        inFlightWrites += 1
        let write = Task { [store] () -> Result<Void, any Error> in
            _ = await previous?.value
            let result: Result<Void, any Error>
            do {
                try await store.save(configuration)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            self.finishWrite(configuration, result: result, scheduled: scheduled)
            return result
        }
        tail = write
        return write
    }

    private func finishWrite(
        _ configuration: KeyFlowConfiguration,
        result: Result<Void, any Error>,
        scheduled: Bool
    ) {
        inFlightWrites -= 1
        switch result {
        case .success:
            lastSaveOutcome = .succeeded
            onSaved?(configuration)
        case let .failure(error):
            lastSaveOutcome = .failed(category: Self.category(of: error))
            onSaveFailed?(error, scheduled)
        }
    }

    /// A content-free description of a load or save failure for diagnostics.
    static func category(of error: any Error) -> String {
        switch error {
        case ConfigurationStoreError.changedByAnotherProcess: "changed by another process"
        case ConfigurationStoreError.storageBusy: "storage busy"
        case ConfigurationStoreError.unreadableConfiguration: "stored file unreadable"
        case ConfigurationStoreError.noRecoverableConfiguration: "damaged, no valid backup"
        case ConfigurationMigrationError.unsupportedSchema: "unsupported schema"
        case ConfigurationMigrationError.invalidSchema: "invalid schema"
        case ConfigurationPersistenceError.readOnly: "read-only"
        default: "storage error"
        }
    }
}
