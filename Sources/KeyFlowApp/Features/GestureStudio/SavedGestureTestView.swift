import KeyFlowCore
import SwiftUI

/// A saved gesture Test Lab can open, for the header's gesture picker.
struct TestLabGestureChoice: Identifiable, Equatable {
    let id: UUID
    let name: String
}

struct SavedGestureTestView: View {
    @StateObject private var test: SavedGestureTestModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    private let definitionID: UUID
    private let choices: [TestLabGestureChoice]
    private let onChoose: (UUID) -> Void

    init(
        appModel: AppModel,
        definitionID: UUID,
        choices: [TestLabGestureChoice] = [],
        onChoose: @escaping (UUID) -> Void = { _ in }
    ) {
        _test = StateObject(
            wrappedValue: SavedGestureTestModel(
                appModel: appModel,
                definitionID: definitionID
            )
        )
        self.definitionID = definitionID
        self.choices = choices
        self.onChoose = onChoose
    }

    var body: some View {
        StudioPage(
            "Test Lab",
            subtitle: "Try a saved gesture and a near miss. Nothing runs while you test.",
            status: { headerStatus }
        ) {
            if test.needsRequalification {
                requalificationNotice
            }
            StudioWorkspace {
                canvas
            } panel: {
                panel
            }
            attemptLog
            StudioPrivacyFootnote(
                text: "Test Lab keeps only the results listed here, never touch paths, and runs no actions."
            )
        }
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

    private var headerStatus: some View {
        VStack(alignment: .trailing, spacing: KFSpacing.s) {
            if choices.count > 1 {
                Picker("Gesture", selection: Binding(get: { definitionID }, set: { onChoose($0) })) {
                    ForEach(choices) { choice in
                        Text(choice.name).tag(choice.id)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: KFLayout.menuControlWidth)
            } else {
                Text(test.definition?.displayName ?? "Unavailable gesture")
                    .font(.kfRowTitle.weight(.medium))
            }
            TouchInputStatusLabel(isListening: test.isInspecting)
        }
    }

    private var requalificationNotice: some View {
        let negatives = test.requiredRequalificationNegatives
        let positives = test.requiredRequalificationPositives
        let completed = test.requalificationPositivePasses + test.requalificationNegativePasses
        return InlineBanner(
            tone: .caution,
            title: "Needs Retest",
            message: negatives == 0
                ? "Recognition changed since this gesture last passed. Pass \(positives) tests of the gesture in a row to turn it back on."
                : "Recognition changed since this sequence last passed. Pass \(positives) tests of the gesture and \(negatives) near misses in a row to turn it back on."
        ) {
            VStack(alignment: .trailing, spacing: KFSpacing.xxs) {
                ProgressView(value: Double(completed), total: Double(max(positives + negatives, 1)))
                    .frame(width: 140)
                    .accessibilityLabel("Retest progress")
                Text(
                    "\(test.requalificationPositivePasses) of \(positives) gestures"
                        + (negatives == 0 ? "" : ", \(test.requalificationNegativePasses) of \(negatives) near misses")
                )
                .font(.kfRowDetail.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private var canvas: some View {
        VStack(alignment: .leading, spacing: KFSpacing.m) {
            VirtualTrackpadView(
                snapshot: test.snapshot,
                trails: test.trails,
                showsTrails: !reduceMotion,
                accessibilityDescription: test.accessibilityDescription
            )
            Text(test.statusMessage)
                .font(.kfRowDetail)
                .foregroundStyle(.secondary)
        }
        .padding(KFSpacing.l)
        .kfCard()
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: KFSpacing.m) {
            Text(test.liveState).font(.kfSectionHeader)
            liveMetric
            Divider()
            Button("Test the Gesture") { test.arm(.shouldMatch) }
                .buttonStyle(.borderedProminent)
                .disabled(!test.isInspecting || test.isArmed)
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Button("Test a Near Miss") { test.arm(.shouldNotMatch) }
                    .disabled(!test.isInspecting || test.isArmed)
                Text("Try something similar that should not trigger it.")
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(KFSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kfCard()
    }

    private var attemptLog: some View {
        SettingsSection("Attempts") {
            if test.attempts.isEmpty {
                SettingsRow("No attempts yet", detail: "Results appear here after each test.")
            } else {
                ForEach(Array(test.attempts.enumerated()), id: \.element.id) { index, attempt in
                    SettingsRow("\(index + 1). \(attempt.expectation.title)", detail: score(attempt)) {
                        HStack(spacing: KFSpacing.s) {
                            if attempt.wasAmbiguous {
                                StatusBadge("Ambiguous", tone: .caution)
                            }
                            StatusBadge(attempt.passed ? "Pass" : "Fail", tone: attempt.passed ? .positive : .caution)
                        }
                    }
                }
            }
        } accessory: {
            if !test.attempts.isEmpty {
                Button("Clear", action: test.clearAttempts).controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var liveMetric: some View {
        if test.usesReleaseTimeShapeEvaluation {
            if let assessment = test.liveShapeAssessment {
                ProgressView(value: assessment.similarity) {
                    Text("Shape match")
                } currentValueLabel: {
                    Text("\(percent(assessment.similarity)), passes at \(percent(assessment.requiredSimilarity))")
                }
                .tint(assessment.didMatch ? Color.green : Color.orange)
            } else {
                Text("Finish the shape, then lift your fingers to check it.")
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView(value: test.liveProgress) {
                Text("Recognition progress")
            } currentValueLabel: {
                Text(percent(test.liveProgress))
            }
        }
    }

    private func score(_ attempt: SavedGestureTestAttempt) -> String {
        if let assessment = attempt.shapeAssessment {
            return "Match \(percent(assessment.similarity)), needs \(percent(assessment.requiredSimilarity))"
        }
        return "Peak progress \(percent(attempt.peakProgress))"
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}
