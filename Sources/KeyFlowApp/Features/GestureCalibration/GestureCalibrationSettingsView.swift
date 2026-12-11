import KeyFlowCore
import SwiftUI

/// Calibration: the current calibration, a review notice after macOS updates,
/// and a guided session that tunes gesture thresholds to this trackpad.
struct GestureCalibrationSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var launch: GestureCalibrationLaunchContext
    @Environment(\.openWindow) private var openWindow
    @State private var isConfirmingReset = false
    @State private var isResetting = false

    var body: some View {
        let status = GestureCalibrationStatus(
            profile: model.gestureSettings.calibrationProfile, systemVersion: .current)
        SettingsPage(
            "Calibration",
            intro: "Calibration measures how you touch this trackpad and tunes gesture thresholds to match."
        ) {
            SettingsSection("Status") {
                SettingsValueRow(title: "Current calibration", value: status.summary)
                if let note = status.reviewNote {
                    InlineBanner(tone: .caution, title: "Review recommended", message: note)
                        .padding(KFSpacing.s)
                }
                if status.canReset {
                    SettingsRow("Use KeyFlow defaults", detail: "Delete the saved calibration.") {
                        Button("Reset Calibration to Defaults…") { isConfirmingReset = true }
                            .disabled(isResetting)
                    }
                }
            }
            SettingsSection(
                "Calibrate", footer: "Calibration never runs actions. Nothing changes until you choose Apply."
            ) {
                SettingsPickerRow(
                    title: "Depth",
                    detail: launch.selection.explanation,
                    style: .segmented,
                    selection: $launch.selection
                ) {
                    ForEach(GestureCalibrationMode.allCases) { Text($0.displayName).tag($0) }
                }
                if let count = trialCount {
                    SettingsValueRow(title: "Guided steps", value: "\(count)")
                }
                if launch.selection == .quick, !hasEnabledGestureFamily {
                    SettingsRow(
                        "No gesture is turned on",
                        detail: "Quick mode measures only how steadily your fingers rest on the trackpad."
                    )
                }
                SettingsRow("Start a guided session", detail: startUnavailableReason) {
                    Button("Start Calibration") {
                        launch.prepareLaunch()
                        openWindow(id: KeyFlowWindowID.calibration)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(startUnavailableReason != nil)
                }
            }
        }
        .confirmationDialog("Reset trackpad calibration?", isPresented: $isConfirmingReset) {
            Button("Reset to Defaults", role: .destructive) {
                isResetting = true
                Task {
                    await model.resetGestureCalibrationToDefaults()
                    isResetting = false
                }
            }
        } message: {
            Text("KeyFlow deletes the saved calibration and uses its default gesture thresholds.")
        }
    }

    private var startUnavailableReason: String? {
        if model.isPaused { return "Resume KeyFlow to calibrate." }
        if model.multitouchStatus != .running { return "Calibration needs a working trackpad." }
        return nil
    }

    private var trialCount: Int? {
        try? GestureCalibrationTrialPlan.plan(for: launch.selection, settings: model.gestureSettings).count
    }

    private var hasEnabledGestureFamily: Bool {
        let settings = model.gestureSettings
        return settings.volumeAdjustment.isEnabled || settings.mute.isEnabled
            || settings.playPause.isEnabled || settings.screenshot.isEnabled
            || settings.customScreenshot.isEnabled || settings.interactiveWindowSwitcherEnabled
    }
}
