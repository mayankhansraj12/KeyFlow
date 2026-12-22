import KeyFlowCore
import SwiftUI

/// Records one chord and explains whether it would run a shortcut right now.
/// Nothing is stored; KeyFlow is paused while the chord is recorded.
struct TriggerInspectorSection: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.secureInputMonitor) private var secureInput
    @Environment(\.frontmostApplication) private var frontmost
    @State private var chord: KeyStroke?
    @State private var isRecording = false

    var body: some View {
        SettingsSection(
            "Why Didn't My Shortcut Run?",
            footer: "Press the shortcut here to see what KeyFlow would do with it in the app that was in front."
        ) {
            SettingsRow("Shortcut to check") {
                ShortcutRecorder(
                    shortcutLabel: chord?.localizedName ?? "Press Shortcut",
                    purpose: .keystroke,
                    isRecording: model.isRecording && isRecording,
                    onRecordingChanged: { value in
                        isRecording = value
                        model.setRecording(value)
                    },
                    onCapture: { keyCode, modifiers in chord = KeyStroke(keyCode: keyCode, modifiers: modifiers) }
                )
                .frame(width: KFLayout.menuControlWidth)
            }
            if let chord {
                SettingsValueRow(title: "Checked in", value: applicationName)
                ForEach(Array(steps(for: chord).enumerated()), id: \.offset) { _, step in
                    SettingsRow(TriggerInspectorPresentation.title(step)) {
                        StatusLabel(
                            step.isBlocking ? "Blocks it" : "OK", tone: step.isBlocking ? .caution : .positive)
                    }
                }
            }
        }
    }

    private var applicationName: String {
        guard let identifier = frontmost?.lastOtherApplication else { return "Any app" }
        return ApplicationSelectionCache.shared.selection(for: identifier)?.name ?? identifier
    }

    private func steps(for chord: KeyStroke) -> [TriggerExplainer.Step] {
        TriggerExplainer.explain(
            keyCode: chord.keyCode,
            modifiers: chord.modifiers,
            configuration: model.currentConfiguration(),
            state: TriggerExplainer.State(
                accessibilityGranted: model.accessibilityGranted,
                secureInputOn: secureInput?.isSecureInputOn ?? false,
                isPaused: model.isPaused,
                frontmostBundleIdentifier: frontmost?.lastOtherApplication
            )
        )
    }
}

/// Plain-language lines for explanation steps.
enum TriggerInspectorPresentation {
    static func title(_ step: TriggerExplainer.Step) -> String {
        switch step {
        case .accessibilityMissing: "KeyFlow needs Accessibility access to see shortcuts."
        case .secureInput: "Another app's Secure Input is hiding key presses."
        case .paused: "KeyFlow is paused."
        case .suspendedInApp: "KeyFlow is paused in the app in front."
        case .noRule: "No shortcut uses these keys."
        case let .disabled(name): "“\(name)” uses these keys but is turned off."
        case let .invalid(name, reason): "“\(name)” needs attention: \(reason)"
        case let .conflicting(name): "“\(name)” shares these keys with another shortcut."
        case let .wrongApp(name): "“\(name)” doesn't work in the app in front."
        case let .overridden(name, by): "“\(name)” is overridden by “\(by)” here."
        case let .wouldRun(name): "“\(name)” would run."
        }
    }
}
