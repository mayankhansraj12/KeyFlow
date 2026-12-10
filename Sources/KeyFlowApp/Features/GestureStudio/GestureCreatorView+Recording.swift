import KeyFlowCore
import SwiftUI

extension GestureCreatorView {
    var recordingWorkspace: some View {
        StudioWorkspace {
            VStack(alignment: .leading, spacing: KFSpacing.m) {
                HStack {
                    Text("Live Recording").font(.kfSectionHeader)
                    Spacer()
                    Text("Up to 8 seconds per example")
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                }
                VirtualTrackpadView(
                    snapshot: creator.snapshot,
                    trails: creator.trails,
                    showsTrails: !reduceMotion,
                    accessibilityDescription: creator.accessibilityDescription
                )
                HStack(spacing: KFSpacing.s) {
                    Circle()
                        .fill(creator.isArmed ? Color.red : Color.secondary)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(creator.statusMessage)
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(KFSpacing.l)
            .kfCard()
        } panel: {
            stepPanel
        }
    }

    private var stepPanel: some View {
        VStack(alignment: .leading, spacing: KFSpacing.m) {
            Label(stageTitle, systemImage: stageIcon).font(.kfSectionHeader)
            Text(stageExplanation)
                .font(.kfRowDetail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(creator.currentInstruction)
                .font(.kfRowTitle.weight(.medium))
                .padding(KFSpacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    KFSurface.tint(.info, contrast: .standard), in: RoundedRectangle(cornerRadius: KFRadius.control))
            if creator.stage != .saved {
                exampleProgress
            }
            if let result = creator.latestAttemptResult {
                GestureCreatorAttemptCompactView(result: result)
            }
            Divider()
            stageControls
        }
        .padding(KFSpacing.l)
        .kfCard()
    }

    @ViewBuilder
    private var stageControls: some View {
        switch creator.stage {
        case .qualified:
            StatusLabel(qualificationTitle, tone: .positive)
            Text("Choose an action below, then save it turned on or off.")
                .font(.kfRowDetail)
                .foregroundStyle(.secondary)
        case .saved:
            StatusLabel("Saved", tone: .positive)
        case .needsRefinement:
            GestureCreatorRefinementView(creator: creator)
        case .configure, .positiveExamples:
            if creator.isArmed {
                Label(
                    "Ready for \(creator.fingerCount) finger\(creator.fingerCount == 1 ? "" : "s")",
                    systemImage: "record.circle"
                )
                .font(.kfRowTitle.weight(.semibold))
                .foregroundStyle(Color.red)
            } else {
                Button(recordButtonTitle) { creator.armNextExample() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!creator.isInspecting)
            }
            if creator.currentExampleCount > 0 {
                Button("Discard Last Example", role: .destructive) { creator.discardLastExample() }
                    .disabled(creator.isArmed)
            }
        }
    }

    private var exampleProgress: some View {
        VStack(alignment: .leading, spacing: KFSpacing.s) {
            HStack {
                Text(creator.exampleProgressTitle).font(.kfRowTitle.weight(.medium))
                Spacer()
                Text("\(creator.currentExampleCount) of \(creator.currentExampleTarget)")
                    .font(.kfValue)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: KFSpacing.xs) {
                ForEach(0..<creator.currentExampleTarget, id: \.self) { index in
                    Capsule()
                        .fill(index < creator.currentExampleCount ? Color.accentColor : KFSurface.cardStroke)
                        .frame(height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(creator.currentExampleCount) of \(creator.currentExampleTarget) examples recorded")
        }
    }
}
