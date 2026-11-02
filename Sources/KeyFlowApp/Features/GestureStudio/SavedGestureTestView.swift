import SwiftUI

struct SavedGestureTestView: View {
    @StateObject private var test: SavedGestureTestModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState

    init(appModel: AppModel, definitionID: UUID) {
        _test = StateObject(
            wrappedValue: SavedGestureTestModel(
                appModel: appModel,
                definitionID: definitionID
            )
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if test.needsRequalification {
                    requalificationNotice
                }
                workspace
                attemptLog
                Label(
                    "Test Lab uses exclusive non-executing input. It stores only the bounded results shown below, never touch paths.",
                    systemImage: "hand.raised.fill"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            test.setWindowActive(controlActiveState != .inactive)
            test.start(maximumFramesPerSecond: reduceMotion ? 30 : 60)
        }
        .onDisappear { test.stop() }
        .onChange(of: reduceMotion) { _, value in
            test.start(maximumFramesPerSecond: value ? 30 : 60)
        }
        .onChange(of: controlActiveState) { _, state in
            test.setWindowActive(state != .inactive)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Test Lab").font(.title2.weight(.semibold))
                Text(test.definition?.displayName ?? "Unavailable gesture")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Label(
                test.isInspecting ? "Actions disabled" : "Unavailable",
                systemImage: test.isInspecting ? "checkmark.shield" : "exclamationmark.triangle"
            )
            .foregroundStyle(test.isInspecting ? Color.green : Color.orange)
        }
    }

    private var requalificationNotice: some View {
        let negatives = test.requiredRequalificationNegatives
        return Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Needs Retest").font(.callout.weight(.semibold))
                Text(
                    negatives == 0
                        ? "Recognition changed since this gesture was last qualified. Pass \(test.requiredRequalificationPositives) intended tests in a row to qualify it again."
                        : "Recognition changed since this sequence was last qualified. Pass \(test.requiredRequalificationPositives) intended tests and \(negatives) near misses in a row to qualify it again."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                Text(
                    "Progress: \(test.requalificationPositivePasses) of \(test.requiredRequalificationPositives) intended"
                        + (negatives == 0 ? "" : " • \(test.requalificationNegativePasses) of \(negatives) near misses")
                )
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundStyle(Color.orange)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var workspace: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                VirtualTrackpadView(
                    snapshot: test.snapshot,
                    trails: test.trails,
                    showsTrails: !reduceMotion,
                    accessibilityDescription: test.accessibilityDescription
                )
                Text(test.statusMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 14) {
                Label(test.liveState, systemImage: "waveform.path.ecg")
                    .font(.headline)
                liveMetric
                Divider()
                Button("Test Intended Gesture") { test.arm(.shouldMatch) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!test.isInspecting || test.isArmed)
                Button("Test a Near Miss") { test.arm(.shouldNotMatch) }
                    .disabled(!test.isInspecting || test.isArmed)
            }
            .padding(18)
            .frame(width: 250)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
        }
    }

    private var attemptLog: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Attempt Log", systemImage: "list.bullet.clipboard")
                    .font(.headline)
                Spacer()
                if !test.attempts.isEmpty {
                    Button("Clear", action: test.clearAttempts)
                }
            }
            if test.attempts.isEmpty {
                Text("No attempts yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(test.attempts.enumerated()), id: \.element.id) { index, attempt in
                    HStack {
                        Text("\(index + 1)").monospacedDigit().frame(width: 28, alignment: .leading)
                        Text(attempt.expectation.title).frame(width: 130, alignment: .leading)
                        Label(
                            attempt.passed ? "Pass" : "Fail",
                            systemImage: attempt.passed ? "checkmark.circle.fill" : "xmark.circle.fill"
                        )
                        .foregroundStyle(attempt.passed ? Color.green : Color.orange)
                        Spacer()
                        if let assessment = attempt.shapeAssessment {
                            Text(
                                "Similarity \(percent(assessment.similarity)) • needs \(percent(assessment.requiredSimilarity))"
                            )
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        } else {
                            Text("Peak activation \(percent(attempt.peakProgress))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if attempt.wasAmbiguous {
                            Text("Ambiguous").font(.caption).foregroundStyle(Color.orange)
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
    }

    @ViewBuilder
    private var liveMetric: some View {
        if test.usesReleaseTimeShapeEvaluation {
            if let assessment = test.liveShapeAssessment {
                ProgressView(value: assessment.similarity)
                    .tint(assessment.didMatch ? Color.green : Color.orange)
                Text(
                    "Shape similarity \(percent(assessment.similarity)) • pass at \(percent(assessment.requiredSimilarity))"
                )
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            } else {
                Label("Complete the trace, then lift to evaluate", systemImage: "hand.raised")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView(value: test.liveProgress)
            Text("\(percent(test.liveProgress)) activation progress")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}
