import KeyFlowCore
import SwiftUI

/// What the Calibration page shows about the applied calibration profile.
struct GestureCalibrationStatus: Equatable {
    let summary: String
    let reviewNote: String?
    let canReset: Bool

    init(profile: GestureCalibrationProfile?, systemVersion: GestureCalibrationSystemVersion) {
        guard let profile else {
            summary = "Using KeyFlow defaults"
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
