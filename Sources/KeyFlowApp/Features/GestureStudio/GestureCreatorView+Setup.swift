import KeyFlowCore
import SwiftUI

extension GestureCreatorView {
    var setupSection: some View {
        VStack(alignment: .leading, spacing: KFSpacing.m) {
            SettingsSection(
                "Setup",
                footer:
                    "Choose 1 to 5 fingers, then perform the gesture. There is no preset to pick: KeyFlow works out the movement, path, click, hold, or lift order after you lift your fingers."
            ) {
                SettingsRow("Name") {
                    TextField("Gesture name", text: $creator.displayName)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: KFLayout.menuControlWidth)
                        .disabled(!creator.canEditSetup)
                }
                SettingsRow("Fingers") {
                    Picker(
                        "Fingers",
                        selection: Binding(
                            get: { creator.fingerCount },
                            set: { creator.updateFingerCount($0) }
                        )
                    ) {
                        ForEach(Array(GestureFrame.supportedContactCounts), id: \.self) { count in
                            Text("\(count)").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: KFLayout.segmentedMaxWidth)
                    .disabled(!creator.canEditSetup)
                }
                if creator.supportedActivations.count > 1 {
                    SettingsRow("Runs", detail: creator.activation.creatorExplanation) {
                        Picker("Runs", selection: $creator.activation) {
                            ForEach(creator.supportedActivations, id: \.self) { activation in
                                Text(activation.creatorLabel).tag(activation)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 360)
                        .disabled(!creator.canEditLearnedPatternSettings)
                    }
                }
            } accessory: {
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
            if let intent = creator.selectedIntent, creator.inferredPattern != nil {
                InlineBanner(
                    tone: .info,
                    title: "Learned: \(intent.creatorTitle)",
                    message: intent.creatorExplanation
                )
            }
            if creator.isEditingExistingGesture, creator.stage == .configure {
                Text("This is a draft. Cancelling leaves the saved gesture unchanged; saving replaces it in one step.")
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
            }
        }
    }

    var coexistenceSection: some View {
        SettingsSection("macOS Gestures", footer: coexistenceFooter) {
            SettingsRow("When KeyFlow takes over") {
                Picker("When KeyFlow takes over", selection: $creator.coexistence) {
                    Text("After a Match").tag(CustomGestureCoexistence.lateSuppression)
                    if creator.fingerCount >= 3, !creator.usesFreeTransform {
                        Text("From First Touch").tag(CustomGestureCoexistence.earlyReservation)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: KFLayout.segmentedMaxWidth)
            }
            if creator.coexistence == .earlyReservation, creator.fingerCount >= 3 {
                SettingsPickerRow(title: "Start area", selection: $creator.earlyReservationZone) {
                    ForEach(GestureSurfaceZone.allCases, id: \.self) { zone in
                        Text(zone.displayLabel).tag(zone)
                    }
                }
            }
        }
    }

    private var coexistenceFooter: String {
        if creator.coexistence == .earlyReservation, creator.fingerCount >= 3 {
            return "The matching macOS gesture is blocked for this finger count in the start area. "
                + "If KeyFlow loses input access, macOS gestures work normally again."
        }
        return creator.fingerCount < 3
            ? "One- and two-finger gestures run alongside normal pointing, clicking, scrolling, and zooming, so use a deliberate, distinctive movement."
            : "Recommended. macOS gestures keep working until KeyFlow recognizes yours."
    }
}
