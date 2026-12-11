import Foundation
import KeyFlowCore

enum GestureCalibrationPersistenceError: LocalizedError {
    case configurationChanged

    var errorDescription: String? {
        "Gesture settings changed while calibration was being saved. Review the result and try again."
    }
}

extension AppModel {
    func beginGestureCalibration(
        sessionID: UUID,
        trial: GestureCalibrationTrial
    ) throws -> any GestureCalibrationSessionControlling {
        try runtime.beginGestureCalibration(sessionID: sessionID, trial: trial)
    }

    func setGestureCalibrationSnapshotHandler(
        _ handler: ((GestureCalibrationLiveSnapshot) -> Void)?
    ) {
        runtime.onCalibrationSnapshot = handler
    }

    func persistGestureCalibration(
        _ selection: GestureCalibrationPersistenceSelection,
        systemVersion: GestureCalibrationSystemVersion = .current
    ) async throws {
        let baselineRevision = revision
        var updatedSettings = gestureSettings
        switch selection {
        case let .candidate(candidate):
            updatedSettings.calibrationProfile = try GestureCalibrationProfile(
                thresholds: candidate.thresholds,
                quality: candidate.quality,
                calibratedAt: .now,
                operatingSystemMajorVersion: systemVersion.majorVersion,
                operatingSystemBuild: systemVersion.build,
                acceptedTrialCount: candidate.acceptedTrialCount,
                completedTrialKinds: candidate.completedTrialKinds
            )
        case .productionDefaults:
            updatedSettings.calibrationProfile = nil
        }

        var configuration = currentConfiguration()
        configuration.revision = baselineRevision + 1
        configuration.gestureSettings = updatedSettings
        try await repository.save(configuration)

        guard revision == baselineRevision else {
            var reconciliation = currentConfiguration()
            reconciliation.revision = max(revision, configuration.revision) + 1
            try await repository.save(reconciliation)
            installPersistedGestureSettings(
                gestureSettings,
                revision: reconciliation.revision
            )
            throw GestureCalibrationPersistenceError.configurationChanged
        }
        installPersistedGestureSettings(updatedSettings, revision: configuration.revision)
    }

    /// Removes an applied calibration profile from Gesture settings. A failure
    /// leaves the profile active and is reported like any other save failure.
    func resetGestureCalibrationToDefaults() async {
        guard gestureSettings.calibrationProfile != nil else { return }
        do {
            try await persistGestureCalibration(.productionDefaults)
        } catch {
            KeyFlowLog.configuration.error(
                "Calibration reset failed: \(error.localizedDescription, privacy: .private)")
            errorMessage = "Could not reset trackpad calibration: \(error.localizedDescription)"
        }
    }
}
