import KeyFlowCore
import SwiftUI

/// One calibration step: the instruction, the live contact view, the five live
/// measurements, and the step's retry, safety, or accepted message.
struct GestureCalibrationTrialView: View {
    @ObservedObject var calibration: GestureCalibrationModel

    var body: some View {
        ScrollView {
            VStack(spacing: KFSpacing.xl) {
                if let trial = calibration.currentTrial {
                    VStack(spacing: KFSpacing.s) {
                        Text(trial.instructionTitle)
                            .font(.kfHero)
                            .multilineTextAlignment(.center)
                        Text(trial.instructionDetail)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 520)
                    }
                    CalibrationContactView(
                        expectedCount: trial.expectedFingerCount,
                        detectedCount: calibration.contactCount,
                        phase: calibration.recognitionPhase
                    )
                    .frame(maxWidth: 520)
                    if trial.kind.isNegativeControl {
                        InlineBanner(
                            tone: .info,
                            title: "Safety measurement",
                            message: "This is not a gesture KeyFlow must recognize. Perform the instruction naturally; "
                                + "any recognizer reaction is recorded as tuning evidence."
                        )
                        .frame(maxWidth: 600)
                    }
                    measurements(trial)
                } else {
                    ProgressView(calibration.statusMessage).controlSize(.large)
                }
                message
                if calibration.suppressionIsDegraded {
                    Label(
                        "System-gesture suppression is unavailable; macOS may also react during a sweep.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(KFSpacing.xxl)
        }
    }

    private func measurements(_ trial: GestureCalibrationTrial) -> some View {
        VStack(spacing: KFSpacing.m) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: KFSpacing.s), count: 5), spacing: KFSpacing.s
            ) {
                MetricTile(value: "\(trial.attempt) / \(GestureCalibrationTrial.maximumAttempt)", label: "Attempt")
                MetricTile(value: "\(calibration.contactCount) / \(trial.expectedFingerCount)", label: "Fingers")
                MetricTile(
                    value: "\(calibration.elapsed.formatted(.number.precision(.fractionLength(2)))) / "
                        + "\(trial.maximumDuration.formatted(.number.precision(.fractionLength(1)))) s",
                    label: "Elapsed"
                )
                MetricTile(
                    value: "\((calibration.maximumMovement * 100).formatted(.number.precision(.fractionLength(1))))%",
                    label: "Max movement"
                )
                MetricTile(value: calibration.recognitionPhase.displayName, label: "Recognizer")
            }
            Text(calibration.statusMessage)
                .font(.kfRowTitle.weight(.medium))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 640)
    }

    @ViewBuilder
    private var message: some View {
        if let reason = calibration.retryReason {
            InlineBanner(tone: .caution, title: "Try that step again", message: reason.guidance)
                .frame(maxWidth: 600)
        } else if let detectedActivity = calibration.acceptedNegativeControlDetectedActivity {
            InlineBanner(
                tone: detectedActivity ? .caution : .positive,
                title: "Safety sample accepted",
                message: detectedActivity
                    ? "The current recognizer reacted, so KeyFlow will use this to tighten the calibrated boundary."
                    : "The recognizer correctly stayed inactive."
            )
            .frame(maxWidth: 600)
        } else if case .feedback(_, _, .accepted, _, _) = calibration.state {
            InlineBanner(
                tone: .positive,
                title: calibration.canAdvance
                    ? "Trial accepted. Continue when ready."
                    : "Trial accepted. Lift the gesture's fingers to continue."
            )
            .frame(maxWidth: 600)
        }
    }
}
