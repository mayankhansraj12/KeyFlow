import KeyFlowCore
import SwiftUI

struct GestureCalibrationWindow: View {
    @StateObject private var calibration: GestureCalibrationModel
    @Environment(\.dismiss) private var dismiss

    init(appModel: AppModel, mode: GestureCalibrationMode) {
        _calibration = StateObject(
            wrappedValue: GestureCalibrationModel(appModel: appModel, mode: mode)
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(minWidth: 680, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .textSelection(.disabled)
        .background(minimizeObserver)
        .onAppear { calibration.startIfNeeded() }
        .onDisappear { calibration.cancel() }
    }

    private var minimizeObserver: some View {
        let model = calibration
        return GestureCalibrationMinimizeObserver { model.handleLifecycleInterruption() }
            .frame(width: 0, height: 0)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Trackpad Calibration", systemImage: "hand.point.up.left.fill")
                    .font(.title3.weight(.semibold))
                Text(calibration.mode.displayName)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                Spacer()
                if calibration.progress.total > 0 {
                    Text(
                        "Step \(min(calibration.progress.completed + 1, calibration.progress.total)) of \(calibration.progress.total)"
                    )
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            if calibration.progress.total > 0 {
                ProgressView(
                    value: Double(calibration.progress.completed),
                    total: Double(calibration.progress.total)
                )
                .accessibilityLabel("Calibration progress")
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    @ViewBuilder
    private var content: some View {
        switch calibration.state {
        case let .blocked(_, reason): blockedView(reason)
        case .reviewing: GestureCalibrationReviewView(calibration: calibration)
        case .fallback: GestureCalibrationFallbackView(calibration: calibration)
        case let .completed(_, outcome):
            terminalView(
                title: outcome.title,
                detail: outcome.detail,
                icon: outcome.icon,
                color: outcome == .appliedCalibration ? .green : .secondary
            )
        case .cancelled:
            terminalView(
                title: "Calibration cancelled",
                detail: "Your existing gesture behavior was not changed.",
                icon: "xmark.circle",
                color: .secondary
            )
        case let .failed(_, failure):
            terminalView(
                title: "Calibration stopped",
                detail: failure.description,
                icon: "exclamationmark.triangle.fill",
                color: .orange
            )
        case .preflight, .preparing, .collecting, .evaluating, .feedback, .analyzing:
            trialView
        case .applying:
            VStack(spacing: 10) {
                ProgressView("Saving calibration…")
                    .controlSize(.large)
                Text("The save cannot be cancelled once started; it finishes even if you close this window.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        case .idle:
            ProgressView("Starting calibration…")
                .controlSize(.large)
        }
    }

    private var trialView: some View {
        ScrollView {
            VStack(spacing: 22) {
                if let trial = calibration.currentTrial {
                    VStack(spacing: 7) {
                        Text(trial.instructionTitle)
                            .font(.title2.weight(.semibold))
                            .multilineTextAlignment(.center)
                        Text(trial.instructionDetail)
                            .font(.callout)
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
                        Label(
                            "This is a safety measurement, not a gesture you must make KeyFlow recognize. Perform the instruction naturally; any recognizer reaction is recorded as tuning evidence.",
                            systemImage: "shield.lefthalf.filled"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: 600, alignment: .leading)
                        .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                    }

                    VStack(spacing: 10) {
                        HStack(spacing: 18) {
                            diagnostic("Attempt", "\(trial.attempt) / \(GestureCalibrationTrial.maximumAttempt)")
                            diagnostic("Contacts", "\(calibration.contactCount) / \(trial.expectedFingerCount)")
                            diagnostic(
                                "Elapsed",
                                "\(calibration.elapsed.formatted(.number.precision(.fractionLength(2)))) / \(trial.maximumDuration.formatted(.number.precision(.fractionLength(1)))) s"
                            )
                            diagnostic(
                                "Max movement",
                                "\((calibration.maximumMovement * 100).formatted(.number.precision(.fractionLength(1))))%"
                            )
                            diagnostic("Recognizer", calibration.recognitionPhase.displayName)
                        }
                        Text(calibration.statusMessage)
                            .font(.callout.weight(.medium))
                            .multilineTextAlignment(.center)
                    }
                    .padding(14)
                    .frame(maxWidth: 600)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                } else {
                    ProgressView(calibration.statusMessage)
                        .controlSize(.large)
                }

                if let reason = calibration.retryReason {
                    Label(reason.guidance, systemImage: "arrow.counterclockwise.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .padding(12)
                        .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                } else if let detectedActivity = calibration.acceptedNegativeControlDetectedActivity {
                    Label(
                        detectedActivity
                            ? "Safety sample accepted. The current recognizer reacted, so KeyFlow will use this evidence to tighten the calibrated boundary."
                            : "Safety sample accepted. The recognizer correctly stayed inactive.",
                        systemImage: detectedActivity ? "slider.horizontal.3" : "checkmark.shield.fill"
                    )
                    .font(.callout)
                    .foregroundStyle(detectedActivity ? Color.orange : Color.green)
                    .padding(12)
                    .background(
                        (detectedActivity ? Color.orange : Color.green).opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                } else if case .feedback(_, _, .accepted, _, _) = calibration.state {
                    Label(
                        calibration.canAdvance
                            ? "Trial accepted. Continue when ready."
                            : "Trial accepted. Lift the gesture's fingers to continue.",
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.green)
                }

                if calibration.suppressionIsDegraded {
                    Label(
                        "System-gesture suppression is unavailable; macOS may also react during a sweep.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(28)
        }
    }

    private func diagnostic(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.callout.weight(.semibold).monospacedDigit())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func blockedView(_ reason: GestureCalibrationBlockReason) -> some View {
        terminalView(
            title: "Calibration unavailable",
            detail: reason.description,
            icon: "hand.raised.slash.fill",
            color: .orange
        )
    }

    private func terminalView(
        title: String,
        detail: String,
        icon: String,
        color: Color
    ) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
                .foregroundStyle(color)
        } description: {
            Text(detail)
        }
    }

    @ViewBuilder
    private var footer: some View {
        HStack {
            if calibration.canCancel {
                Button("Cancel") {
                    calibration.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            Spacer()
            switch calibration.state {
            case .feedback(_, _, .accepted, _, _):
                Button("Next") { calibration.advance() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!calibration.canAdvance)
            case .feedback(_, _, .retry, _, _):
                Button("Try Again") { calibration.retry() }
                    .keyboardShortcut(.defaultAction)
            case let .reviewing(_, candidate, _):
                Button("Recalibrate") { calibration.recalibrate() }
                if calibration.hasAppliedProfile {
                    Button("Remove Calibration") { calibration.useDefaults() }
                        .help("Delete the saved calibration and use KeyFlow's production defaults")
                }
                if candidate.thresholds == .productionDefault {
                    Button("Keep Current Settings") { calibration.keepCurrentSettings() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Keep Current Settings") { calibration.keepCurrentSettings() }
                    Button("Apply Calibration") { calibration.applyCandidate() }
                        .keyboardShortcut(.defaultAction)
                }
            case .fallback:
                Button("Run Calibration Again") { calibration.recalibrate() }
                if calibration.hasAppliedProfile {
                    Button("Remove Calibration") { calibration.useDefaults() }
                        .help("Delete the saved calibration and use KeyFlow's production defaults")
                }
                Button("Keep Current Settings") { calibration.keepCurrentSettings() }
                    .keyboardShortcut(.defaultAction)
            case .completed, .cancelled, .failed, .blocked:
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            case .idle, .preflight, .preparing, .collecting, .evaluating, .analyzing, .applying:
                EmptyView()
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }
}
