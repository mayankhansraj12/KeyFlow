import Foundation
import KeyFlowCore

/// Export, import, and the backup browser. Planning reads only the chosen
/// file; nothing in it runs, opens, or resolves before the user confirms.
@MainActor
extension AppModel {
    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    }

    func exportConfiguration(sections: [ExportSection]) throws -> Data {
        try ConfigurationExporter.export(currentConfiguration(), sections: sections, appVersion: appVersion)
    }

    /// Checks and classifies an export file off the main actor.
    func planImport(_ data: Data) async throws -> ImportPlan {
        let current = currentConfiguration()
        return try await Task.detached(priority: .userInitiated) {
            try ConfigurationImportPlanner.plan(data, current: current)
        }.value
    }

    /// Backs up the current settings, then applies `plan` as one change.
    func applyImport(_ plan: ImportPlan, mode: ImportMode) async throws {
        guard isConfigurationEditable else { throw ConfigurationPersistenceError.readOnly }
        try await repository.backUpNow()
        var updated = ConfigurationImportPlanner.apply(plan, to: currentConfiguration(), mode: mode)
        updated.revision = revision
        installLoadedConfiguration(updated)
        commitChanges()
        await repository.flush()
        configurationNotice =
            mode == .merge
            ? "Imported settings were added turned off. Review them, then turn on the ones you want."
            : "Imported settings replaced the selected sections. A backup of the previous settings was kept."
    }

    func configurationArchives() async -> [ConfigurationArchiveDescriptor] {
        await repository.listArchives()
    }

    func restoreConfigurationArchive(id: String) async {
        do {
            let report = try await repository.restoreArchive(id: id)
            installLoadedConfiguration(report.configuration)
            configurationStatus = .ready
            repository.isReadOnly = false
            configurationNotice = "The selected backup was restored. The previous settings were set aside beside it."
            publishRuntimeSnapshot()
        } catch {
            KeyFlowLog.configuration.error("Archive restore failed: \(error.localizedDescription, privacy: .private)")
            errorMessage = "Could not restore that backup: \(error.localizedDescription)"
        }
    }

    func trashConfigurationArchive(id: String) async {
        do {
            try await repository.trashArchive(id: id)
        } catch {
            errorMessage = "Could not move that file to the Trash: \(error.localizedDescription)"
        }
    }

    func configurationArchiveURL(id: String) async -> URL? {
        await repository.archiveURL(id: id)
    }
}
