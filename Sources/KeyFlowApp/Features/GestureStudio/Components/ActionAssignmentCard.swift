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
    let family: ActionTriggerFamily
    let action: ActionDefinition?
    var recording: KeyRecordingControl?
    let onActionChange: (ActionDefinition?) -> Void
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
                    ActionEditorRows(
                        action: action,
                        family: family,
                        allowsUnassigned: true,
                        recording: recording,
                        onChange: onActionChange
                    )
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
            family: creator.qualifiedDefinition?.activation.actionFamily ?? .discreteGesture,
            action: creator.assignedAction,
            recording: creator.appModel.keyRecordingControl,
            onActionChange: { creator.setAssignedAction($0) },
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
            family: .discreteGesture,
            action: builder.assignedAction,
            recording: builder.appModel.keyRecordingControl,
            onActionChange: { builder.setAssignedAction($0) },
            conflict: builder.enableConflictReport?.conflicts.first,
            saveError: builder.saveError,
            isSaving: builder.isSaving,
            canEnable: builder.canSaveEnabled,
            onSave: { enabled in Task { await builder.saveQualifiedDefinition(enabled: enabled) } }
        )
    }
}
