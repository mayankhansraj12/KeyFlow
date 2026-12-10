import KeyFlowCore
import SwiftUI

/// Teach KeyFlow a gesture: set up, record examples, check them, then assign
/// an action and save. Sections live in the `GestureCreatorView+` files; the
/// lifecycle hooks stay here.
struct GestureCreatorView: View {
    @ObservedObject var creator: GestureCreatorModel
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.controlActiveState) var controlActiveState
    @State var showsDetails = false

    static let steps = ["Set Up", "Teach", "Check", "Save"]

    var body: some View {
        StudioPage(
            creator.isEditingExistingGesture ? "Re-teach Gesture" : "New Gesture",
            subtitle: creator.isEditingExistingGesture
                ? "The saved version keeps working until the replacement passes its checks and is saved."
                : "Perform the gesture naturally. KeyFlow learns it from your examples, then checks it.",
            status: { touchStatus }
        ) {
            StepIndicator(steps: Self.steps, current: creationStep)
            setupSection
            if creator.stage == .configure || creator.isShapeSelected {
                shapeOptions
            }
            if creator.canEditSetup {
                coexistenceSection
            }
            if creator.stage != .configure, creator.stage != .saved {
                recordingWorkspace
            }
            if creator.stage == .qualified || creator.stage == .saved {
                ActionAssignmentCard(creator: creator)
            }
            details
            StudioPrivacyFootnote(
                text:
                    "Recording and testing never run actions. Raw examples stay in memory and are discarded when you save or leave; only the learned gesture is stored."
            )
        }
        .onAppear {
            creator.setWindowActive(controlActiveState != .inactive)
            creator.start(maximumFramesPerSecond: reduceMotion ? 30 : 60)
        }
        .onDisappear { creator.suspendInspection() }
        .onChange(of: reduceMotion) { _, newValue in
            creator.start(maximumFramesPerSecond: newValue ? 30 : 60)
        }
        .onChange(of: controlActiveState) { _, state in
            creator.setWindowActive(state != .inactive)
        }
    }

    @ViewBuilder
    private var touchStatus: some View {
        if creator.isInspecting {
            TouchInputStatusLabel(isListening: true)
        } else {
            VStack(alignment: .trailing, spacing: KFSpacing.xxs) {
                StatusLabel(creator.touchInputStatusTitle, tone: .caution)
                    .font(.kfRowDetail.weight(.medium))
                if let detail = creator.touchInputStatusDetail {
                    Text(detail)
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 300, alignment: .trailing)
                }
                if creator.canRetryInspection {
                    Button("Retry Touch Input") { creator.retryInspection() }
                        .buttonStyle(.link)
                        .font(.kfRowDetail)
                }
            }
        }
    }

    /// Evidence and the derived draft, collapsed by default.
    @ViewBuilder
    private var details: some View {
        let hasEvidence =
            !creator.attemptResults.isEmpty || creator.testReport != nil
            || creator.derivedGesture != nil || creator.inferredPattern != nil
        if hasEvidence {
            DisclosureGroup("Details", isExpanded: $showsDetails) {
                VStack(alignment: .leading, spacing: KFSpacing.m) {
                    if let learned = creator.inferredPattern {
                        SettingsValueRow(title: "Learned from example 1", value: learned.evidence.creatorSummary)
                            .kfCard()
                    }
                    if let derivedGesture = creator.derivedGesture {
                        SettingsValueRow(
                            title: "Derived draft",
                            value: derivedGesture.compiledGesture.primitive.summary
                        )
                        .kfCard()
                    }
                    if !creator.attemptResults.isEmpty {
                        GestureCreatorAttemptEvidenceView(results: creator.attemptResults)
                    }
                    if let report = creator.testReport {
                        GestureTestLabEvidenceView(report: report)
                    }
                }
                .padding(.top, KFSpacing.s)
            }
            .font(.kfSectionHeader)
        }
    }
}
