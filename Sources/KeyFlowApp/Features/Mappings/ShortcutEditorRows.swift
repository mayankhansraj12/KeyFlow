import KeyFlowCore
import SwiftUI

/// The expanded editor of one shortcut: application, keys, reservation, and
/// the actions that apply to it.
struct ShortcutEditorRows: View {
    @EnvironmentObject private var model: AppModel
    let mapping: Mapping
    let application: ApplicationSelection?
    let hasConflict: Bool

    private var status: ShortcutStatus {
        ShortcutPresentation.status(for: mapping, hasConflict: hasConflict)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            SettingsRow("Application", detail: application?.url.path ?? "Choose the app this shortcut opens.") {
                Button(application == nil ? "Choose App…" : "Change…") {
                    model.chooseApplication(forMappingID: mapping.id)
                }
            }
            Divider()
            SettingsRow("Shortcut", detail: "Click, then press the keys. Include ⌘, ⌃, or ⌥, or use F1–F20 alone.") {
                ShortcutRecorder(
                    shortcutLabel: mapping.trigger.displayName,
                    isRecording: model.isRecording,
                    onRecordingChanged: { model.setRecording($0) },
                    onCapture: { keyCode, modifiers in
                        model.updateMapping(id: mapping.id) {
                            $0.trigger.keyCode = keyCode
                            $0.trigger.modifiers = modifiers
                        }
                    }
                )
                .frame(width: KFLayout.menuControlWidth)
            }
            Divider()
            SettingsToggleRow(
                title: "Reserve for KeyFlow",
                detail: "The active app does not also receive this shortcut.",
                isOn: Binding(
                    get: { mapping.consumesKeyboardInput },
                    set: { value in model.updateMapping(id: mapping.id) { $0.consumesKeyboardInput = value } }
                )
            )
            if let message = status.message, status != .incomplete {
                InlineBanner(tone: .caution, title: message)
                    .padding(.horizontal, KFLayout.rowPaddingH)
                    .padding(.bottom, KFSpacing.s)
            }
            actions
        }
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
                Button("Open Now") { model.testMapping(mapping) }
                    .disabled(!ShortcutPresentation.canOpenNow(mapping, hasConflict: hasConflict))
            }
            Spacer()
            Button("Delete Shortcut", role: .destructive) {
                model.deleteMapping(id: mapping.id)
            }
        }
        .padding(.horizontal, KFLayout.rowPaddingH)
        .padding(.vertical, KFLayout.rowPaddingV)
    }
}
