import Foundation
import KeyFlowCore

@MainActor
extension AppModel {
    var isConfigurationEditable: Bool { configurationStatus.allowsEditing }
    var hasPendingConfigurationSave: Bool { repository.hasPendingWrites }

    /// Loads the stored configuration and tells the user about any recovery or
    /// unavailable content. A failed load leaves the model read-only.
    func loadConfiguration() async {
        configurationStatus = .loading
        do {
            let report = try await repository.loadReport()
            installLoadedConfiguration(report.configuration)
            completeLoad(report)
        } catch {
            handleLoadFailure(error)
        }
    }

    /// Reloads from disk, discarding unsaved edits (Retry / Reload).
    func reloadConfiguration() async {
        repository.discardPendingWrite()
        await loadConfiguration()
        publishRuntimeSnapshot()
    }

    func restoreNewestConfigurationBackup() async {
        do {
            let report = try await repository.restoreNewestBackup()
            installLoadedConfiguration(report.configuration)
            completeLoad(report)
            publishRuntimeSnapshot()
        } catch {
            KeyFlowLog.configuration.error("Backup restore failed: \(error.localizedDescription, privacy: .private)")
            errorMessage = "Could not restore a backup: \(error.localizedDescription)"
        }
    }

    func resetConfigurationToDefaults() async {
        do {
            let configuration = try await repository.resetToDefaults(revision: max(revision, 0) + 1)
            installLoadedConfiguration(configuration)
            completeLoad(ConfigurationLoadReport(configuration: configuration))
            configurationNotice =
                "KeyFlow's settings were reset to defaults. The previous configuration file was kept beside it."
            publishRuntimeSnapshot()
        } catch {
            KeyFlowLog.configuration.error(
                "Configuration reset failed: \(error.localizedDescription, privacy: .private)")
            errorMessage = "Could not reset the configuration: \(error.localizedDescription)"
        }
    }

    /// Writes any coalesced edit now and waits for queued writes.
    func flushPendingConfigurationSave() async {
        await repository.flush()
    }

    /// Like `flushPendingConfigurationSave()`, but gives up after `timeout`.
    /// Returns whether every write finished in time.
    func flushPendingConfigurationSave(timeout: Duration) async -> Bool {
        let gate = FlushGate()
        return await withCheckedContinuation { continuation in
            gate.continuation = continuation
            Task { @MainActor in
                await self.repository.flush()
                gate.resume(returning: true)
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                gate.resume(returning: false)
            }
        }
    }

    /// Admits a committed edit, or refuses it with a message and restores the
    /// configuration in effect so the refused change is never silently lost.
    func acceptsConfigurationEdits() -> Bool {
        guard !configurationStatus.allowsEditing else { return true }
        let message =
            configurationStatus == .loading
            ? "KeyFlow is still loading its configuration. Try that change again in a moment."
            : ConfigurationPersistenceError.readOnly.errorDescription
        if errorMessage == nil { errorMessage = message }
        installLoadedConfiguration(runtimePublication.committed ?? KeyFlowConfiguration(revision: revision))
        return false
    }

    func configurePersistenceCallbacks() {
        repository.onSaved = { [weak self] saved in
            // The launch-time Dock mirror follows the configuration only once
            // the configuration that contains the choice is on disk.
            self?.applicationPresentation.prepareHiddenFromDock(saved.applicationPreferences.hideFromDock)
        }
        repository.onSaveFailed = { [weak self] error, scheduled in
            self?.handleSaveFailure(error, scheduled: scheduled)
        }
    }

    private func completeLoad(_ report: ConfigurationLoadReport) {
        let hideFromDock = report.configuration.applicationPreferences.hideFromDock
        applicationPresentation.prepareHiddenFromDock(hideFromDock)
        dockVisibilityRequiresRelaunch = applicationPresentation.isHiddenFromDock != hideFromDock
        repository.isReadOnly = false
        configurationStatus = .ready
        for warning in report.warnings {
            KeyFlowLog.configuration.error("Configuration storage warning: \(warning.rawValue, privacy: .public)")
        }
        if let recovery = report.recovery {
            KeyFlowLog.configuration.notice(
                "Configuration recovered from a backup: \(recovery.reason.rawValue, privacy: .public)"
            )
        }
        let unavailable = report.configuration.gestureSettings.unavailableItemCount
        if unavailable > 0 {
            KeyFlowLog.configuration.notice("Configuration kept \(unavailable, privacy: .public) unavailable item(s)")
        }
        configurationNotice = Self.notice(for: report)
    }

    private func handleLoadFailure(_ error: any Error) {
        KeyFlowLog.configuration.error("Configuration load failed: \(error.localizedDescription, privacy: .private)")
        // The stored Dock choice is unknown: show the presentation in effect and
        // leave the launch-time mirror untouched.
        var configuration = currentConfiguration()
        configuration.applicationPreferences.hideFromDock = applicationPresentation.isHiddenFromDock
        installLoadedConfiguration(configuration)
        dockVisibilityRequiresRelaunch = false
        enterReadOnlyConfiguration(.loadFailed(message: error.localizedDescription))
    }

    private func handleSaveFailure(_ error: any Error, scheduled: Bool) {
        KeyFlowLog.configuration.error(
            "Configuration save failed: \(error.localizedDescription, privacy: .private)"
        )
        if case ConfigurationStoreError.changedByAnotherProcess = error {
            enterReadOnlyConfiguration(.changedByAnotherProcess)
        } else if scheduled {
            errorMessage = "Could not save configuration: \(error.localizedDescription)"
        }
    }

    private func enterReadOnlyConfiguration(_ reason: ConfigurationReadOnlyReason) {
        repository.isReadOnly = true
        configurationStatus = .readOnly(reason)
    }

    private static func notice(for report: ConfigurationLoadReport) -> String? {
        var lines: [String] = []
        if let recovery = report.recovery {
            let kept = recovery.preservedFileName.map { " The previous file was kept as “\($0)”." } ?? ""
            switch recovery.reason {
            case .corruptPrimary:
                lines.append(
                    "KeyFlow's configuration file was damaged, so settings were restored from a backup "
                        + "(revision \(recovery.restoredRevision)).\(kept)"
                )
            case .missingPrimary:
                lines.append(
                    "KeyFlow's configuration file was missing, so settings were restored from the newest backup "
                        + "(revision \(recovery.restoredRevision))."
                )
            case .requestedByUser:
                lines.append("Settings were restored from backup revision \(recovery.restoredRevision).\(kept)")
            }
        }
        let unavailable = report.configuration.gestureSettings.unavailableItemCount
        if unavailable > 0 {
            lines.append(
                "\(unavailable) saved item\(unavailable == 1 ? "" : "s") could not be loaded by this version of "
                    + "KeyFlow. \(unavailable == 1 ? "It is" : "They are") kept unchanged and stay inactive."
            )
        }
        if report.warnings.contains(.loadedConfigurationNotPersisted) {
            lines.append("KeyFlow could not update the configuration file yet; it will retry with your next change.")
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}

/// Resumes a continuation once, whichever of the flush or timeout finishes first.
@MainActor
private final class FlushGate {
    var continuation: CheckedContinuation<Bool, Never>?

    func resume(returning value: Bool) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}
