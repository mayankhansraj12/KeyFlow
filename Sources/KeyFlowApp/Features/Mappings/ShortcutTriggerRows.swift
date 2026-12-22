import KeyFlowCore
import SwiftUI

/// How a shortcut is triggered, as the editor offers it.
enum ShortcutTriggerStyle: CaseIterable, Identifiable {
    case keys
    case tap
    case doubleTap

    /// The least disruptive key to start from: rarely used on its own, and
    /// away from the hand that types most shortcuts.
    static let initialTapKey = ModifierTapKey.rightCommand

    var id: Self { self }

    var title: String {
        switch self {
        case .keys: "Shortcut Keys"
        case .tap: "Tap a Modifier"
        case .doubleTap: "Double-Tap a Modifier"
        }
    }

    init(_ trigger: TriggerDefinition) {
        guard trigger.kind == .modifierTap else {
            self = .keys
            return
        }
        self = trigger.tapCount == 2 ? .doubleTap : .tap
    }

    /// The trigger after choosing this style. Tapping keeps the chosen key;
    /// going back to keys starts unrecorded, because a modifier key alone
    /// can't be a key combination.
    func applied(to trigger: TriggerDefinition) -> TriggerDefinition {
        switch self {
        case .keys:
            trigger.kind == .keyboard ? trigger : TriggerDefinition(kind: .keyboard)
        case .tap:
            .modifierTap(trigger.modifierTapKey ?? Self.initialTapKey, count: 1)
        case .doubleTap:
            .modifierTap(trigger.modifierTapKey ?? Self.initialTapKey, count: 2)
        }
    }
}

/// The trigger rows of the shortcut editor: how it is triggered, then either a
/// recorder for keys or a menu of the eight modifier keys.
struct ShortcutTriggerRows: View {
    let trigger: TriggerDefinition
    let recording: KeyRecordingControl
    let onChange: (TriggerDefinition) -> Void

    private var style: ShortcutTriggerStyle { ShortcutTriggerStyle(trigger) }

    var body: some View {
        SettingsPickerRow(title: "Triggered by", selection: styleBinding) {
            ForEach(ShortcutTriggerStyle.allCases) { style in
                Text(style.title).tag(style)
            }
        }
        Divider()
        switch style {
        case .keys:
            SettingsRow("Shortcut", detail: "Click, then press the keys. Include ⌘, ⌃, or ⌥, or use F1–F20 alone.") {
                ShortcutRecorder(
                    shortcutLabel: trigger.localizedName,
                    isRecording: recording.isRecording,
                    onRecordingChanged: recording.setRecording,
                    onCapture: { keyCode, modifiers in
                        onChange(TriggerDefinition(kind: .keyboard, keyCode: keyCode, modifiers: modifiers))
                    }
                )
                .frame(width: KFLayout.menuControlWidth)
            }
        case .tap, .doubleTap:
            SettingsPickerRow(title: "Modifier key", detail: tapDetail, selection: keyBinding) {
                ForEach(ModifierTapKey.allCases) { key in
                    Text(key.menuTitle).tag(key as ModifierTapKey?)
                }
            }
        }
    }

    private var tapDetail: String {
        let gesture = style == .doubleTap ? "Press it twice quickly" : "Press and release it quickly"
        return "\(gesture), with nothing else held. The key still works normally."
    }

    private var styleBinding: Binding<ShortcutTriggerStyle> {
        Binding(
            get: { style },
            set: { newStyle in
                guard newStyle != style else { return }
                // The recorder is about to go away; don't leave KeyFlow paused.
                if recording.isRecording { recording.setRecording(false) }
                onChange(newStyle.applied(to: trigger))
            }
        )
    }

    private var keyBinding: Binding<ModifierTapKey?> {
        Binding(
            get: { trigger.modifierTapKey },
            set: { key in
                guard let key else { return }
                onChange(.modifierTap(key, count: style == .doubleTap ? 2 : 1))
            }
        )
    }
}
