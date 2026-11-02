import KeyFlowCore
import SwiftUI

/// What Gesture settings shows about the applied calibration profile.
struct GestureCalibrationStatus: Equatable {
    let summary: String
    let reviewNote: String?
    let canReset: Bool

    init(profile: GestureCalibrationProfile?, systemVersion: GestureCalibrationSystemVersion) {
        guard let profile else {
            summary = "Trackpad calibration: production defaults"
            reviewNote = nil
            canReset = false
            return
        }
        let date = profile.calibratedAt.formatted(date: .abbreviated, time: .omitted)
        summary = "Calibrated \(date) · Quality: \(profile.quality.displayName)"
        canReset = true
        // An unreadable build is unknown, not a change.
        let currentBuild = systemVersion.build == "unknown" ? "" : systemVersion.build
        switch profile.reviewReason(currentMajorVersion: systemVersion.majorVersion, currentBuild: currentBuild) {
        case nil:
            reviewNote = nil
        case let .operatingSystemUpgraded(calibrated, current):
            reviewNote = "Review recommended: calibrated on macOS \(calibrated), now macOS \(current)."
        case let .operatingSystemUpdated(calibrated, current):
            reviewNote = "Review recommended: macOS was updated since calibration (\(calibrated) → \(current))."
        }
    }
}

/// Calibration entry, status, review recommendation, and reset for Gesture settings.
struct GestureCalibrationStatusView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isConfirmingReset = false
    @State private var isResetting = false

    var body: some View {
        let status = GestureCalibrationStatus(
            profile: model.gestureSettings.calibrationProfile,
            systemVersion: .current
        )
        VStack(alignment: .trailing, spacing: 6) {
            GestureCalibrationEntryButton()
            Text(status.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let reviewNote = status.reviewNote {
                Label(reviewNote, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if status.canReset {
                Button("Reset Calibration to Defaults…") { isConfirmingReset = true }
                    .buttonStyle(.link)
                    .font(.caption)
                    .disabled(isResetting)
            }
        }
        .multilineTextAlignment(.trailing)
        .confirmationDialog(
            "Reset trackpad calibration?",
            isPresented: $isConfirmingReset
        ) {
            Button("Reset to Defaults", role: .destructive) {
                isResetting = true
                Task {
                    await model.resetGestureCalibrationToDefaults()
                    isResetting = false
                }
            }
        } message: {
            Text("KeyFlow deletes the saved calibration and uses its production gesture thresholds.")
        }
    }
}
