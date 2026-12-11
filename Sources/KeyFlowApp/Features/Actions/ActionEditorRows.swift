import KeyFlowCore
import SwiftUI

/// Pauses KeyFlow while keys are recorded, so the keys being recorded don't
/// also run a shortcut. Pages without a model record without pausing.
struct KeyRecordingControl {
    let isRecording: Bool
    let setRecording: (Bool) -> Void
}

/// The action rows of an editor: a categorized action menu and the control for
/// the chosen action's argument. Place it inside a `SettingsSection`.
struct ActionEditorRows: View {
    let action: ActionDefinition?
    let family: ActionTriggerFamily
    var allowsUnassigned = false
    var recording: KeyRecordingControl?
    let onChange: (ActionDefinition?) -> Void

    var body: some View {
        SettingsRow("Action", detail: action.map { ActionPresentation.summary(for: $0).title }) {
            Picker("Action", selection: kindBinding) {
                if allowsUnassigned {
                    Text("Unassigned").tag(nil as ActionKind?)
                }
                ForEach(groups, id: \.category) { group in
                    Section(group.category.displayName) {
                        ForEach(group.kinds) { kind in
                            Label(kind.displayName, systemImage: ActionCatalog.descriptor(for: kind).symbolName)
                                .tag(kind as ActionKind?)
                        }
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: KFLayout.menuControlWidth, alignment: .trailing)
        }
        if let action {
            ActionArgumentRow(action: action, recording: recording, onChange: { onChange($0) })
        }
    }

    private var kindBinding: Binding<ActionKind?> {
        Binding(
            get: { action?.kind },
            set: { kind in
                guard kind != action?.kind else { return }
                onChange(kind.map(ActionPresentation.initialAction(for:)))
            }
        )
    }

    private var groups: [(category: ActionCategory, kinds: [ActionKind])] {
        let kinds = ActionCatalog.actions(for: family)
        return ActionCategory.allCases.compactMap { category in
            let members = kinds.filter { ActionCatalog.descriptor(for: $0).category == category }
            return members.isEmpty ? nil : (category, members)
        }
    }
}

extension AppModel {
    /// Recording keys for an action pauses KeyFlow like recording a shortcut.
    var keyRecordingControl: KeyRecordingControl {
        KeyRecordingControl(isRecording: isRecording, setRecording: { [weak self] in self?.setRecording($0) })
    }
}
