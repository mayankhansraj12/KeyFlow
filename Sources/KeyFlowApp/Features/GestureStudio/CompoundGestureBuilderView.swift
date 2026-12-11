import KeyFlowCore
import SwiftUI

struct CompoundGestureBuilderView: View {
    @ObservedObject var builder: CompoundGestureBuilderModel
    let onCreatePrimitive: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        StudioPage(
            "New Sequence",
            subtitle:
                "Chain gestures you've already taught, without lifting your fingers, then test the whole sequence.",
            status: { TouchInputStatusLabel(isListening: builder.stage == .qualifying && builder.isInspecting) }
        ) {
            if builder.sources.isEmpty {
                emptyLibrary
            } else {
                sequenceEditor
                if builder.stage != .configure { qualificationWorkspace }
                if builder.stage == .qualified || builder.stage == .saved {
                    ActionAssignmentCard(builder: builder)
                }
                StudioPrivacyFootnote(
                    text:
                        "Testing never runs actions. Only the sequence's stages and its pass count are saved; touch data stays in memory."
                )
            }
        }
        .onAppear {
            builder.reloadSources()
            builder.setWindowActive(controlActiveState != .inactive)
            if builder.stage == .qualifying {
                builder.start(maximumFramesPerSecond: reduceMotion ? 30 : 60)
            }
        }
        .onDisappear { builder.stop() }
        .onChange(of: builder.stage) { _, stage in
            if stage == .qualifying {
                builder.start(maximumFramesPerSecond: reduceMotion ? 30 : 60)
            } else {
                builder.stop()
            }
        }
        .onChange(of: reduceMotion) { _, value in
            guard builder.stage == .qualifying else { return }
            builder.start(maximumFramesPerSecond: value ? 30 : 60)
        }
        .onChange(of: controlActiveState) { _, state in
            builder.setWindowActive(state != .inactive)
        }
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Create Building Blocks First", systemImage: "square.stack.3d.up.slash")
        } description: {
            Text(
                "A sequence needs at least two single-step gestures that use the same number of fingers and have passed their checks."
            )
        } actions: {
            Button("New Gesture", action: onCreatePrimitive)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }

    private var sequenceEditor: some View {
        SettingsSection("Sequence", footer: builder.statusMessage) {
            SettingsRow("Name") {
                TextField("Sequence name", text: $builder.displayName)
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .frame(width: KFLayout.menuControlWidth)
                    .disabled(builder.stage != .configure)
                    .accessibilityLabel("Sequence name")
            }
            SettingsRow("Stages") {
                Picker(
                    "Stages",
                    selection: Binding(get: { builder.stageCount }, set: { builder.setStageCount($0) })
                ) {
                    Text("2").tag(2)
                    Text("3").tag(3)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
                .disabled(builder.stage != .configure)
            }
            ForEach(0..<builder.stageCount, id: \.self) { index in
                stageRow(index)
            }
        } accessory: {
            if builder.stage == .configure {
                Button("Continue to Testing") { builder.compose() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!builder.canCompose)
            } else {
                Button("Start Over", role: .destructive) { builder.reset() }
            }
        }
    }

    private func stageRow(_ index: Int) -> some View {
        SettingsRow(
            "Stage \(index + 1)",
            detail: builder.selectedSource(at: index)?.librarySummary
                ?? (index == builder.stageCount - 1 ? "Final stage" : "Keep your fingers down to continue")
        ) {
            Picker(
                "Stage \(index + 1)",
                selection: Binding<UUID?>(
                    get: { builder.selectedSourceIDs[index] },
                    set: { builder.selectSource($0, at: index) }
                )
            ) {
                Text("Choose a gesture").tag(nil as UUID?)
                ForEach(builder.sourceOptions(for: index)) { source in
                    Text("\(source.displayName), \(source.fingerCountLabel)").tag(source.id as UUID?)
                }
            }
            .labelsHidden()
            .frame(width: KFLayout.menuControlWidth)
            .disabled(builder.stage != .configure)
        }
    }

    private var qualificationWorkspace: some View {
        StudioWorkspace {
            VStack(alignment: .leading, spacing: KFSpacing.m) {
                HStack {
                    Text("Live Sequence").font(.kfSectionHeader)
                    Spacer()
                    Text(builder.liveState).font(.kfRowDetail).foregroundStyle(.secondary)
                }
                VirtualTrackpadView(
                    snapshot: builder.snapshot,
                    trails: builder.trails,
                    showsTrails: !reduceMotion,
                    accessibilityDescription: builder.accessibilityDescription
                )
                ProgressView(value: builder.liveProgress) {
                    Text("Recognition progress").font(.kfRowDetail)
                }
            }
            .padding(KFSpacing.l)
            .kfCard()
        } panel: {
            qualificationCard
        }
    }

    private var qualificationCard: some View {
        VStack(alignment: .leading, spacing: KFSpacing.m) {
            Label(qualificationTitle, systemImage: qualificationIcon).font(.kfSectionHeader)
            evidenceRow("Complete sequences", value: builder.positivePassCount, target: 5)
            evidenceRow("Near misses", value: builder.negativePassCount, target: 3)
            Divider()
            switch builder.stage {
            case .qualifying:
                Text(nextTestInstruction)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(builder.isArmed ? "Waiting for Gesture…" : "Start Next Test") {
                    builder.armNextTest()
                }
                .buttonStyle(.borderedProminent)
                .disabled(builder.isArmed || !builder.isInspecting)
            case .needsRefinement:
                StatusLabel(builder.statusMessage, tone: .caution)
                Button("Reset Tests") { builder.retryQualification() }
            case .qualified:
                StatusLabel("Passed its checks", tone: .positive)
                Text("Choose an action below, then save it turned on or off.")
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
            case .saved:
                StatusLabel("Saved to My Gestures", tone: .positive)
            case .configure:
                EmptyView()
            }
        }
        .padding(KFSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kfCard()
    }

    private var qualificationTitle: String {
        switch builder.stage {
        case .qualifying: "Testing"
        case .needsRefinement: "Needs Another Look"
        case .qualified: "Passed"
        case .saved: "Saved"
        case .configure: "Testing"
        }
    }

    private var qualificationIcon: String {
        switch builder.stage {
        case .qualifying: "testtube.2"
        case .needsRefinement: "exclamationmark.triangle"
        case .qualified: "checkmark.seal"
        case .saved: "checkmark.circle"
        case .configure: "testtube.2"
        }
    }

    private var nextTestInstruction: String {
        builder.nextExpectation == .shouldMatch
            ? "Keep every finger down while moving through each stage in order."
            : "Perform a similar sequence that must not trigger this gesture."
    }

    private func evidenceRow(_ title: String, value: Int, target: Int) -> some View {
        ProgressView(value: Double(value), total: Double(target)) {
            Text(title).font(.kfRowTitle.weight(.medium))
        } currentValueLabel: {
            Text("\(value) of \(target)").font(.kfValue)
        }
    }
}
