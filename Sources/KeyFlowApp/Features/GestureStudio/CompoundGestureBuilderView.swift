import KeyFlowCore
import SwiftUI

struct CompoundGestureBuilderView: View {
    @ObservedObject var builder: CompoundGestureBuilderModel
    let onCreatePrimitive: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if builder.sources.isEmpty {
                    emptyLibrary
                } else {
                    sequenceEditor
                    if builder.stage != .configure { qualificationWorkspace }
                    if builder.stage == .qualified || builder.stage == .saved {
                        CompoundGestureActionView(builder: builder)
                    }
                    privacyNotice
                }
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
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

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Create Sequence")
                    .font(.title2.weight(.semibold))
                Text("Chain qualified gestures without lifting, then prove the complete sequence.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Label("Actions disabled while testing", systemImage: "checkmark.shield")
                .font(.callout.weight(.medium))
                .foregroundStyle(Color.green)
        }
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Create Building Blocks First", systemImage: "square.stack.3d.up.slash")
        } description: {
            Text("A sequence needs at least two qualified single-stage gestures with the same finger count.")
        } actions: {
            Button("Create Gesture", action: onCreatePrimitive)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }

    private var sequenceEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Sequence Definition", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.headline)
                Spacer()
                Picker(
                    "Stage count",
                    selection: Binding(
                        get: { builder.stageCount },
                        set: { builder.setStageCount($0) }
                    )
                ) {
                    Text("2 stages").tag(2)
                    Text("3 stages").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
                .disabled(builder.stage != .configure)
            }
            TextField("Sequence name", text: $builder.displayName)
                .textFieldStyle(.roundedBorder)
                .disabled(builder.stage != .configure)
                .accessibilityLabel("Sequence name")
            VStack(spacing: 10) {
                ForEach(0..<builder.stageCount, id: \.self) { index in
                    stageRow(index)
                    if index < builder.stageCount - 1 {
                        Image(systemName: "arrow.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
            }
            Divider()
            HStack(spacing: 12) {
                if builder.stage == .configure {
                    Button("Build Test Draft") { builder.compose() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!builder.canCompose)
                } else {
                    Button("Start Over", role: .destructive) { builder.reset() }
                }
                Text(builder.statusMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private func stageRow(_ index: Int) -> some View {
        HStack(spacing: 14) {
            Text("\(index + 1)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Color.accentColor)
                .frame(width: 34, height: 34)
                .background(Color.accentColor.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(index == builder.stageCount - 1 ? "Final stage" : "Continue while fingers stay down")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker(
                    "Stage \(index + 1)",
                    selection: Binding<UUID?>(
                        get: { builder.selectedSourceIDs[index] },
                        set: { builder.selectSource($0, at: index) }
                    )
                ) {
                    Text("Choose a qualified gesture").tag(nil as UUID?)
                    ForEach(builder.sourceOptions(for: index)) { source in
                        Text("\(source.displayName) · \(source.fingerCountLabel)")
                            .tag(source.id as UUID?)
                    }
                }
                .labelsHidden()
                .disabled(builder.stage != .configure)
            }
            Spacer(minLength: 0)
            if let source = builder.selectedSource(at: index) {
                Label(source.conciseBehavior, systemImage: source.gestureSymbolName)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
    }

    private var qualificationWorkspace: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Live Sequence", systemImage: "hand.draw")
                        .font(.headline)
                    Spacer()
                    Text(builder.liveState)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                VirtualTrackpadView(
                    snapshot: builder.snapshot,
                    trails: builder.trails,
                    showsTrails: !reduceMotion,
                    accessibilityDescription: builder.accessibilityDescription
                )
                ProgressView(value: builder.liveProgress)
                    .accessibilityLabel("Sequence recognition progress")
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
            qualificationCard
                .frame(width: 300)
        }
    }

    private var qualificationCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(qualificationTitle, systemImage: qualificationIcon)
                .font(.headline)
            evidenceRow("Complete sequence", value: builder.positivePassCount, target: 5)
            evidenceRow("Near misses", value: builder.negativePassCount, target: 3)
            Divider()
            switch builder.stage {
            case .qualifying:
                Text(nextTestInstruction)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button(builder.isArmed ? "Waiting for Gesture…" : "Start Next Test") {
                    builder.armNextTest()
                }
                .buttonStyle(.borderedProminent)
                .disabled(builder.isArmed || !builder.isInspecting)
            case .needsRefinement:
                Text(builder.statusMessage)
                    .font(.callout)
                    .foregroundStyle(Color.orange)
                Button("Reset Qualification") { builder.retryQualification() }
            case .qualified:
                Label("Qualified", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Color.green)
                Text("Assign an action below, or save the sequence disabled.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case .saved:
                Label("Saved to My Gestures", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color.green)
            case .configure:
                EmptyView()
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private var qualificationTitle: String {
        switch builder.stage {
        case .qualifying: "Qualification"
        case .needsRefinement: "Needs Refinement"
        case .qualified: "Evidence Passed"
        case .saved: "Saved"
        case .configure: "Qualification"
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
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title).font(.callout.weight(.medium))
                Spacer()
                Text("\(value) / \(target)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(value), total: Double(target))
        }
    }

    private var privacyNotice: some View {
        Label(
            "Qualification never executes actions. Only the processed stage definitions and aggregate pass count can be saved; touch frames and trails remain in bounded memory.",
            systemImage: "hand.raised.fill"
        )
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
