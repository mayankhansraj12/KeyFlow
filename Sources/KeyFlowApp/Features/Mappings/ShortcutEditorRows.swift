import KeyFlowCore
import SwiftUI

/// The expanded editor of one shortcut: what it does, what triggers it, where
/// it works, reservation, and the actions that apply to it.
struct ShortcutEditorRows: View {
    private enum RecordingTarget {
        case trigger
        case keystroke
    }

    @EnvironmentObject private var model: AppModel
    let mapping: Mapping
    let hasConflict: Bool
    @State private var recordingTarget: RecordingTarget?

    private var status: ShortcutStatus {
        ShortcutPresentation.status(for: mapping, hasConflict: hasConflict)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            VStack(spacing: 0) {
                ActionEditorRows(
                    action: mapping.action,
                    family: .keyboard,
                    recording: recordingControl(for: .keystroke),
                    onChange: { action in
                        guard let action else { return }
                        model.updateMapping(id: mapping.id) {
                            $0.action = action
                            $0.name = ActionPresentation.summary(for: action).title
                        }
                    }
                )
            }
            Divider()
            VStack(spacing: 0) {
                ShortcutTriggerRows(trigger: mapping.trigger, recording: recordingControl(for: .trigger)) { trigger in
                    model.updateMapping(id: mapping.id) { $0.trigger = trigger }
                }
            }
            Divider()
            VStack(spacing: 0) {
                ApplicationConditionRow(condition: mapping.applicationCondition) { condition in
                    model.updateMapping(id: mapping.id) { $0.applicationCondition = condition }
                }
            }
            // A tapped modifier is never held back from the app, so there is
            // nothing to reserve.
            if mapping.trigger.kind == .keyboard {
                Divider()
                SettingsToggleRow(
                    title: "Reserve for KeyFlow",
                    detail: "The active app does not also receive this shortcut.",
                    isOn: Binding(
                        get: { mapping.consumesKeyboardInput },
                        set: { value in model.updateMapping(id: mapping.id) { $0.consumesKeyboardInput = value } }
                    )
                )
            }
            if mapping.canRepeatWhileHeld {
                Divider()
                SettingsToggleRow(
                    title: "Repeat while held",
                    detail: "Holding the shortcut keeps pressing the keys, at your Mac's key repeat speed.",
                    isOn: Binding(
                        get: { mapping.repeatsWhileHeld == true },
                        set: { value in
                            model.updateMapping(id: mapping.id) { $0.repeatsWhileHeld = value ? true : nil }
                        }
                    )
                )
            }
            if let message = status.message, status != .incomplete {
                InlineBanner(tone: .caution, title: message)
                    .padding(.horizontal, KFLayout.rowPaddingH)
                    .padding(.bottom, KFSpacing.s)
            }
            actions
        }
    }

    /// Only the recorder that started recording shows it, though both pause
    /// KeyFlow through the same model flag.
    private func recordingControl(for target: RecordingTarget) -> KeyRecordingControl {
        KeyRecordingControl(
            isRecording: model.isRecording && recordingTarget == target,
            setRecording: { value in
                recordingTarget = value ? target : nil
                model.setRecording(value)
            }
        )
    }

    private var actions: some View {
        HStack(spacing: KFSpacing.s) {
            if status == .off {
                Text("Ready to use.").font(.kfRowDetail).foregroundStyle(.secondary)
                Button("Turn On") {
                    model.updateMapping(id: mapping.id) { $0.isEnabled = true }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Run Now") { model.testMapping(mapping) }
                    .disabled(!ShortcutPresentation.canOpenNow(mapping, hasConflict: hasConflict))
            }
            Spacer()
            Button("Duplicate") { model.duplicateMapping(id: mapping.id) }
            Button("Delete Shortcut", role: .destructive) {
                model.deleteMapping(id: mapping.id)
            }
        }
        .padding(.horizontal, KFLayout.rowPaddingH)
        .padding(.vertical, KFLayout.rowPaddingV)
    }
}
