import KeyFlowCore
import SwiftUI

struct GestureCreatorView: View {
    @ObservedObject var creator: GestureCreatorModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                creationProgress
                configurationCard
                if creator.stage == .configure || creator.isShapeSelected {
                    shapeOptions
                }
                if creator.canEditSetup {
                    coexistenceCard
                }
                if creator.stage != .configure, creator.stage != .saved {
                    recordingWorkspace
                }
                if !creator.attemptResults.isEmpty {
                    GestureCreatorAttemptEvidenceView(results: creator.attemptResults)
                }
                if let report = creator.testReport {
                    GestureTestLabEvidenceView(report: report)
                }
                if creator.stage == .qualified || creator.stage == .saved {
                    GestureActionAssignmentView(creator: creator)
                }
                privacyNotice
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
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

    private var shapeOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label("Path Flexibility", systemImage: "scribble.variable")
                    .font(.headline)
                Spacer()
                Label("Position-independent", systemImage: "location.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Choose how KeyFlow should normalize a learned free-form path.")
                .font(.callout)
                .foregroundStyle(.secondary)
            GestureShapeFlexibilityPicker(selection: shapeFlexibility)
            Divider()
            GestureMatchThresholdControl(
                percentage: $creator.shapeMatchThresholdPercentage
            )
            if creator.coexistence == .earlyReservation {
                Text(
                    "The path itself is position-independent, but the selected early-reservation policy still requires its configured start zone. Choose Preserve macOS Until Match for an unrestricted start position."
                )
                .font(.footnote)
                .foregroundStyle(Color.orange)
            }
            Label(
                "Applied only when the recording is learned as a shape. Position is always ignored; raw paths are never saved.",
                systemImage: "info.circle"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .disabled(!(creator.canEditSetup || creator.canEditLearnedPatternSettings))
    }

    private var coexistenceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Native Gesture Coexistence", systemImage: "hand.raised")
                .font(.headline)
            Picker("Policy", selection: $creator.coexistence) {
                Text("Preserve macOS Until Match").tag(CustomGestureCoexistence.lateSuppression)
                if creator.fingerCount >= 3, !creator.usesFreeTransform {
                    Text("Reserve From Contact Start").tag(CustomGestureCoexistence.earlyReservation)
                }
            }
            .pickerStyle(.segmented)
            if creator.coexistence == .earlyReservation, creator.fingerCount >= 3 {
                HStack {
                    Text("Required start zone")
                    Spacer()
                    Picker("Required start zone", selection: $creator.earlyReservationZone) {
                        ForEach(GestureSurfaceZone.allCases, id: \.self) { zone in
                            Text(zone.displayLabel).tag(zone)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                Label(
                    "Exclusive reservation can prevent the matching macOS trackpad gesture from running. It activates only for this exact finger count and start zone, and fails open if event-tap access is unavailable.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote)
                .foregroundStyle(Color.orange)
            } else {
                Text(
                    creator.fingerCount < 3
                        ? "One- and two-finger gestures are opt-in and execute alongside normal pointer, click, scroll, and zoom behavior. Use a deliberate, distinctive movement."
                        : "Recommended. KeyFlow leaves native gestures alone until this custom gesture has committed."
                )
                .font(.footnote)
                .foregroundStyle(creator.fingerCount < 3 ? Color.orange : Color.secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(creator.isEditingExistingGesture ? "Re-teach Gesture" : "Create Gesture")
                    .font(.title2.weight(.semibold))
                Text(
                    creator.isEditingExistingGesture
                        ? "Re-teach recognition safely. The saved version remains active until the replacement is verified and saved."
                        : "Record naturally. KeyFlow learns the pattern from your touch response, then verifies repeated examples."
                )
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 5) {
                Label(
                    creator.touchInputStatusTitle,
                    systemImage: creator.touchInputStatusSystemImage
                )
                .font(.callout.weight(.medium))
                .foregroundStyle(creator.isInspecting ? Color.green : Color.orange)
                if let detail = creator.touchInputStatusDetail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 330, alignment: .trailing)
                }
                if creator.canRetryInspection {
                    Button("Retry Touch Input") { creator.retryInspection() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
    }

    private var creationProgress: some View {
        HStack(spacing: 8) {
            ForEach(Array(["Define", "Teach", "Verify", "Save"].enumerated()), id: \.offset) {
                index, title in
                HStack(spacing: 8) {
                    Image(systemName: index < creationStep ? "checkmark.circle.fill" : "\(index + 1).circle.fill")
                        .foregroundStyle(index <= creationStep ? Color.accentColor : Color.secondary.opacity(0.45))
                    Text(title)
                        .font(.callout.weight(index == creationStep ? .semibold : .regular))
                        .foregroundStyle(index <= creationStep ? Color.primary : Color.secondary)
                    if index < 3 {
                        Rectangle()
                            .fill(index < creationStep ? Color.accentColor.opacity(0.65) : Color.secondary.opacity(0.2))
                            .frame(height: 1)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 4)
    }

    private var configurationCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Recording Setup", systemImage: "slider.horizontal.3")
                .font(.headline)
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Name")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    TextField("Gesture name", text: $creator.displayName)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!creator.canEditSetup)
                }
                .frame(minWidth: 240)
                VStack(alignment: .leading, spacing: 7) {
                    Text("Fingers")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Picker(
                        "Fingers",
                        selection: Binding(
                            get: { creator.fingerCount },
                            set: { creator.updateFingerCount($0) }
                        )
                    ) {
                        ForEach(Array(GestureFrame.supportedContactCounts), id: \.self) {
                            count in
                            Text("\(count)").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(!creator.canEditSetup)
                }
                .frame(width: 220)
                Spacer(minLength: 4)
                if creator.stage == .configure {
                    Button(creator.isEditingExistingGesture ? "Record Replacement" : "Record First Example") {
                        creator.begin()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!creator.isInspecting)
                } else {
                    Button("Start Over", role: .destructive) { creator.reset() }
                }
            }
            if let learned = creator.inferredPattern,
                let intent = creator.selectedIntent
            {
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "waveform.path.ecg.rectangle")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Learned Pattern")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(intent.creatorTitle)
                            .font(.headline)
                        Text(intent.creatorExplanation)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text(learned.evidence.creatorSummary)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Text("From example 1")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }
                .padding(14)
                .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            }
            if creator.isEditingExistingGesture, creator.stage == .configure {
                Label(
                    "This is a draft edit. Cancelling leaves the saved gesture unchanged; saving replaces it atomically.",
                    systemImage: "arrow.triangle.2.circlepath"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            if creator.supportedActivations.count > 1 {
                HStack(spacing: 14) {
                    Text("Activation")
                        .font(.callout.weight(.medium))
                    Picker("Activation", selection: $creator.activation) {
                        ForEach(creator.supportedActivations, id: \.self) { activation in
                            Text(activation.creatorLabel).tag(activation)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 420)
                    .disabled(!creator.canEditLearnedPatternSettings)
                    Spacer()
                    Text(creator.activation.creatorExplanation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Text(
                "Choose 1–5 fingers, then perform the gesture without selecting a preset. KeyFlow derives movement direction, path, spacing, rotation, click, hold, or lift order after the complete release."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private var recordingWorkspace: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Live Recording", systemImage: "record.circle")
                        .font(.headline)
                    Spacer()
                    Text("8 s / 480 frame limit")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                VirtualTrackpadView(
                    snapshot: creator.snapshot,
                    trails: creator.trails,
                    showsTrails: !reduceMotion,
                    accessibilityDescription: creator.accessibilityDescription
                )
                HStack(spacing: 8) {
                    Circle()
                        .fill(creator.isArmed ? Color.red : Color.secondary)
                        .frame(width: 7, height: 7)
                    Text(creator.statusMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))

            workflowCard
                .frame(width: 280)
        }
    }

    private var workflowCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(stageTitle, systemImage: stageIcon)
                .font(.headline)
            Text(stageExplanation)
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(creator.currentInstruction)
                .font(.callout.weight(.medium))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            if creator.stage != .saved {
                exampleProgress
            }
            if let result = creator.latestAttemptResult {
                GestureCreatorAttemptCompactView(result: result)
            }
            Divider()
            if creator.stage == .qualified {
                Label(qualificationTitle, systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Color.green)
                Text("Assign a compatible action, then save disabled or explicitly enable it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if creator.stage == .saved {
                Label("Saved", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color.green)
            } else if creator.stage == .needsRefinement {
                GestureCreatorRefinementView(creator: creator)
            } else {
                if creator.isArmed {
                    Label(
                        "Ready for \(creator.fingerCount) finger\(creator.fingerCount == 1 ? "" : "s")",
                        systemImage: "record.circle"
                    )
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.red)
                } else {
                    Button(recordButtonTitle) { creator.armNextExample() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!creator.isInspecting)
                }
                if creator.currentExampleCount > 0 {
                    Button("Discard Last Example", role: .destructive) {
                        creator.discardLastExample()
                    }
                    .disabled(creator.isArmed)
                }
            }
            if let derivedGesture = creator.derivedGesture {
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    Text("Derived draft")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(derivedGesture.compiledGesture.primitive.summary)
                        .font(.callout.monospacedDigit())
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private var exampleProgress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(creator.exampleProgressTitle)
                    .font(.callout.weight(.medium))
                Spacer()
                Text("\(creator.currentExampleCount) / \(creator.currentExampleTarget)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(0..<creator.currentExampleTarget, id: \.self) { index in
                    Capsule()
                        .fill(index < creator.currentExampleCount ? Color.accentColor : Color.secondary.opacity(0.2))
                        .frame(height: 7)
                }
            }
        }
    }

    private var privacyNotice: some View {
        Label {
            Text(
                "Recording and Test Lab execute no actions. Raw examples stay in bounded memory and are destroyed after save or when you leave; only the processed definition is persisted."
            )
        } icon: {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(Color.accentColor)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
