import KeyFlowCore
import SwiftUI

/// Review of a replay-qualified candidate. Nothing is saved until Apply.
struct GestureCalibrationReviewView: View {
    @ObservedObject var calibration: GestureCalibrationModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let candidate = calibration.candidate {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(candidate.responsiveness.title)
                            .font(.title2.weight(.semibold))
                        Text(candidate.responsiveness.detail)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 14) {
                        metric(
                            "Intentional trials",
                            value:
                                "\(candidate.comparison.candidate.acceptedIntentionalTrialCount)/\(candidate.comparison.candidate.intentionalTrialCount)",
                            icon: "hand.thumbsup.fill"
                        )
                        metric(
                            "Safety reactions",
                            value:
                                "\(candidate.comparison.productionDefault.falsePositiveCount) → \(candidate.comparison.candidate.falsePositiveCount)",
                            icon: "shield.checkered"
                        )
                        metric(
                            "Swipe commit",
                            value: latencyChange(candidate.comparison),
                            icon: "timer"
                        )
                        metric(
                            "Quality",
                            value: candidate.quality.displayName,
                            icon: "gauge.with.dots.needle.50percent"
                        )
                    }
                    Text(
                        "KeyFlow replayed every labelled trial with production defaults and with this profile. \(currentSettingsNote)"
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                if let error = calibration.persistenceError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            .padding(28)
        }
    }

    private var currentSettingsNote: String {
        calibration.hasAppliedProfile
            ? "Your saved calibration stays active until you apply a new one or restore defaults."
            : "Gestures keep using production defaults until you apply this profile."
    }

    private func latencyChange(_ comparison: GestureCalibrationReplayComparison) -> String {
        guard let baseline = comparison.productionDefault.medianCommitLatency,
            let candidate = comparison.candidate.medianCommitLatency
        else { return "Not measured" }
        return "\(Int((baseline * 1_000).rounded())) → \(Int((candidate * 1_000).rounded())) ms"
    }

    private func metric(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
            Text(value)
                .font(.title3.weight(.semibold))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Shown when no safe profile qualified or a step ran out of attempts. It never
/// changes saved settings unless the user explicitly removes their calibration.
struct GestureCalibrationFallbackView: View {
    @ObservedObject var calibration: GestureCalibrationModel

    var body: some View {
        ContentUnavailableView {
            Label("No safe custom profile yet", systemImage: "shield.slash.fill")
                .foregroundStyle(.orange)
        } description: {
            VStack(spacing: 8) {
                Text(
                    calibration.analysisFailureReason?.analysisGuidance
                        ?? "The recorded controls did not produce a safe custom boundary."
                )
                if calibration.analysisFailureReason == .attemptLimitReached {
                    Text(
                        "\(calibration.acceptedTrialCount) of \(calibration.plannedTrialCount) steps were accepted before that step. Run calibration again when you are ready."
                    )
                }
                Text(currentSettingsNote)
                if let error = calibration.persistenceError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 540)
        }
    }

    private var currentSettingsNote: String {
        calibration.hasAppliedProfile
            ? "Nothing has been saved, and your existing calibration remains active. Keep it, or choose Remove Calibration to return to KeyFlow's production defaults."
            : "Nothing has been saved. KeyFlow keeps using its production defaults."
    }
}
