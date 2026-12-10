import KeyFlowCore
import SwiftUI

/// Choose an action for a qualified gesture or sequence and save it, turned on
/// or off. Shared by the gesture creator and the sequence builder.
struct ActionAssignmentCard: View {
    struct Saved {
        let title: String
        let message: String
        let nextTitle: String
        let onNext: () -> Void
    }

    let saved: Saved?
    let isUpdate: Bool
    let actionKinds: [ActionKind]
    @Binding var actionKind: ActionKind?
    let applicationValue: String
    let onChooseApplication: () -> Void
    let conflict: GestureConflict?
    let saveError: String?
    let isSaving: Bool
    let canEnable: Bool
    let onSave: (_ enabled: Bool) -> Void

    var body: some View {
        if let saved {
            InlineBanner(tone: .positive, title: saved.title, message: saved.message) {
                Button(saved.nextTitle, action: saved.onNext)
            }
        } else {
            VStack(alignment: .leading, spacing: KFSpacing.m) {
                SettingsSection(
                    isUpdate ? "Action and Update" : "Action and Save",
                    footer: "You can save it turned off without choosing an action."
                ) {
                    SettingsPickerRow(title: "Action", selection: $actionKind) {
                        Text("Unassigned").tag(nil as ActionKind?)
                        ForEach(actionKinds) { kind in
                            Text(kind.displayName).tag(kind as ActionKind?)
                        }
                    }
                    if actionKind == .launchApplication {
                        applicationRow
                    }
                    SettingsRow("Save") {
                        HStack(spacing: KFSpacing.s) {
                            if isSaving { ProgressView().controlSize(.small) }
                            Button(isUpdate ? "Update Turned Off" : "Save Turned Off") { onSave(false) }
                                .disabled(isSaving)
                            Button(isUpdate ? "Update and Turn On" : "Save and Turn On") { onSave(true) }
                                .buttonStyle(.borderedProminent)
                                .disabled(isSaving || !canEnable)
                        }
                    }
                }
                if let conflict {
                    InlineBanner(
                        tone: conflict.severity.tone,
                        title: conflict.title,
                        message: conflict.explanation
                    )
                }
                if let saveError {
                    InlineBanner(tone: .critical, title: "Couldn't save", message: saveError)
                }
            }
        }
    }

    private var applicationRow: some View {
        SettingsRow("Application") {
            HStack(spacing: KFSpacing.s) {
                if let application = ApplicationSelection.resolve(storedValue: applicationValue) {
                    Image(nsImage: application.icon)
                        .resizable()
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                    Text(application.name).lineLimit(1)
                } else {
                    Text("None").foregroundStyle(.secondary)
                }
                Button("Choose…", action: onChooseApplication)
            }
        }
    }
}

extension ActionAssignmentCard {
    init(creator: GestureCreatorModel) {
        self.init(
            saved: creator.stage == .saved
                ? Saved(
                    title: creator.isEditingExistingGesture ? "Gesture Updated" : "Saved to My Gestures",
                    message: "The gesture is stored. Its raw recordings have been discarded.",
                    nextTitle: "New Gesture",
                    onNext: { creator.prepareForCreation() }
                ) : nil,
            isUpdate: creator.isEditingExistingGesture,
            actionKinds: creator.compatibleActionKinds,
            actionKind: Binding(get: { creator.selectedActionKind }, set: { creator.selectActionKind($0) }),
            applicationValue: creator.selectedActionValue,
            onChooseApplication: { creator.chooseApplication() },
            conflict: creator.enableConflictReport?.conflicts.first,
            saveError: creator.saveError,
            isSaving: creator.isSaving,
            canEnable: creator.canSaveEnabled && !(creator.enableConflictReport?.isBlocking ?? false),
            onSave: { enabled in Task { await creator.saveQualifiedDefinition(enabled: enabled) } }
        )
    }

    init(builder: CompoundGestureBuilderModel) {
        self.init(
            saved: builder.stage == .saved
                ? Saved(
                    title: "Saved to My Gestures",
                    message: "The sequence is stored. Its test recordings have been discarded.",
                    nextTitle: "New Sequence",
                    onNext: { builder.reset() }
                ) : nil,
            isUpdate: false,
            actionKinds: builder.compatibleActionKinds,
            actionKind: Binding(get: { builder.selectedActionKind }, set: { builder.selectActionKind($0) }),
            applicationValue: builder.selectedActionValue,
            onChooseApplication: { builder.chooseApplication() },
            conflict: builder.enableConflictReport?.conflicts.first,
            saveError: builder.saveError,
            isSaving: builder.isSaving,
            canEnable: builder.canSaveEnabled,
            onSave: { enabled in Task { await builder.saveQualifiedDefinition(enabled: enabled) } }
        )
    }
}
