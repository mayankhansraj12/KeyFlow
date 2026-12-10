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
        VStack(alignment: .leading, spacing: KFSpacing.m) {
            HStack(spacing: KFSpacing.s) {
                Text("Trackpad Calibration").font(.kfCardTitle)
                StatusBadge(calibration.mode.displayName, tone: .info)
                Spacer()
                if calibration.progress.total > 0 {
                    Text(
                        "Step \(min(calibration.progress.completed + 1, calibration.progress.total)) of \(calibration.progress.total)"
                    )
                    .font(.kfValue)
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
        .padding(.horizontal, KFSpacing.xxl)
        .padding(.vertical, KFSpacing.l)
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
                title: "Calibration Cancelled",
                detail: "Your existing gesture behavior was not changed.",
                icon: "xmark.circle",
                color: .secondary
            )
        case let .failed(_, failure):
            terminalView(
                title: "Calibration Stopped",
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
        GestureCalibrationTrialView(calibration: calibration)
    }

    private func blockedView(_ reason: GestureCalibrationBlockReason) -> some View {
        terminalView(
            title: "Calibration Unavailable",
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
