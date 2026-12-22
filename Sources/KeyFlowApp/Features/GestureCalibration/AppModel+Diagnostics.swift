import Foundation
import KeyFlowCore

extension AppModel {
    func exportDiagnostics() {
        let profile = gestureSettings.calibrationProfile
        var snapshot = DiagnosticsSnapshot(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                ?? "development",
            appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "development",
            configurationSchema: KeyFlowConfiguration.currentSchemaVersion,
            configurationRevision: revision,
            mappingCount: mappings.count(where: { $0.trigger.kind.isKeyboardFamily }),
            enabledMappingCount: mappings.count(where: { $0.trigger.kind.isKeyboardFamily && $0.isEnabled }),
            keyboardStatus: keyboardStatusDescription,
            multitouchStatus: multitouchStatusDescription,
            calibrationAlgorithmVersion: profile?.algorithmVersion,
            calibrationQuality: profile?.quality.rawValue,
            calibrationAcceptedTrialCount: profile?.acceptedTrialCount,
            normalGestureMetrics: runtime.normalGestureRecognitionMetrics,
            accessibilityGranted: accessibilityGranted,
            inputMonitoringGranted: inputMonitoringGranted,
            postEventGranted: postEventGranted,
            screenRecordingGranted: screenRecordingGranted,
            configurationState: configurationStateDiagnostics
        )
        snapshot.keyboardTapResets = runtime.keyboardTapResetCount
        do {
            if let url = try diagnosticsExporter.export(snapshot) {
                KeyFlowLog.application.notice("Diagnostics exported to \(url.path, privacy: .private)")
            }
        } catch {
            KeyFlowLog.application.error("Diagnostics export failed: \(error.localizedDescription, privacy: .private)")
            errorMessage = "Could not export diagnostics: \(error.localizedDescription)"
        }
    }

    /// Stored schema and the last load, save and recovery outcomes, without content.
    var configurationStateDiagnostics: ConfigurationStateDiagnostics {
        var state = ConfigurationStateDiagnostics()
        switch repository.lastLoadOutcome {
        case .notLoaded:
            state.load = "not loaded"
        case let .failed(category):
            state.load = "failed (\(category))"
        case let .loaded(report):
            state.storedSchema = report.storedSchemaVersion
            state.load = report.storedSchemaVersion == nil ? "no stored file (defaults)" : "loaded"
            if let schema = report.storedSchemaVersion, schema < KeyFlowConfiguration.currentSchemaVersion {
                state.load = "migrated from schema \(schema)"
            }
            state.recovery = report.recovery.map { "restored revision \($0.restoredRevision) (\($0.reason.rawValue))" }
            state.warnings = report.warnings.map(\.rawValue)
        }
        switch repository.lastSaveOutcome {
        case .none: state.lastSave = "none this session"
        case .succeeded: state.lastSave = "succeeded"
        case let .failed(category): state.lastSave = "failed (\(category))"
        }
        switch configurationStatus {
        case .loading: state.editing = "loading"
        case .ready: state.editing = "ready"
        case .readOnly(.loadFailed): state.editing = "read-only (load failed)"
        case .readOnly(.changedByAnotherProcess): state.editing = "read-only (changed by another process)"
        }
        state.unavailableItems = gestureSettings.unavailableItemCount
        return state
    }
}
