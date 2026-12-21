import AppKit
import KeyFlowCore
import SwiftUI

/// Records a global shortcut and explains inline why a chord was rejected.
struct ShortcutRecorder: View {
    let shortcutLabel: String
    var purpose: ShortcutRecordingPurpose = .trigger
    let isRecording: Bool
    let onRecordingChanged: (Bool) -> Void
    let onCapture: (UInt16, ModifierKeys) -> Void
    @State private var rejection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ShortcutRecorderButton(
                shortcutLabel: shortcutLabel,
                purpose: purpose,
                isRecording: isRecording,
                onRecordingChanged: { recording in
                    rejection = nil
                    onRecordingChanged(recording)
                },
                onCapture: onCapture,
                onReject: { rejection = $0 }
            )
            .frame(maxWidth: .infinity)
            if isRecording, let rejection {
                Text(rejection)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// What a recording is for: a shortcut KeyFlow listens for must include a
/// modifier, while keys a Press Keys action sends may be any single key.
enum ShortcutRecordingPurpose: Equatable {
    case trigger
    case keystroke
}

/// The decision the recorder makes for one key press while recording.
enum ShortcutRecordingDecision: Equatable {
    case cancel
    case capture(UInt16, ModifierKeys)
    case reject(String)

    static let cancelKeyCode: UInt16 = 53

    static func evaluate(keyCode: UInt16, modifiers: ModifierKeys, purpose: ShortcutRecordingPurpose = .trigger)
        -> Self
    {
        if keyCode == cancelKeyCode { return .cancel }
        if purpose == .keystroke {
            guard KeyStroke(keyCode: keyCode, modifiers: modifiers).isSendable else {
                return .reject("Press a key, not only modifier keys, or Esc to cancel.")
            }
            return .capture(keyCode, modifiers)
        }
        guard KeyboardShortcutRules.isAllowed(keyCode: keyCode, modifiers: modifiers) else {
            let reason = MappingValidationError.shortcutRequiresModifier.errorDescription ?? ""
            return .reject("\(reason) Press another combination, or Esc to cancel.")
        }
        return .capture(keyCode, modifiers)
    }
}

private struct ShortcutRecorderButton: NSViewRepresentable {
    let shortcutLabel: String
    let purpose: ShortcutRecordingPurpose
    let isRecording: Bool
    let onRecordingChanged: (Bool) -> Void
    let onCapture: (UInt16, ModifierKeys) -> Void
    let onReject: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            title: shortcutLabel, target: context.coordinator, action: #selector(Coordinator.toggleRecording))
        button.bezelStyle = .rounded
        button.setButtonType(.momentaryPushIn)
        context.coordinator.button = button
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.parent = self
        if !isRecording, context.coordinator.isMonitoring {
            // The model already ended recording (timeout, resign-active or the menu);
            // only release the monitor instead of reporting back during a view update.
            context.coordinator.cancelRecording(notify: false)
        }
        button.title =
            isRecording
            ? (purpose == .keystroke ? "Press keys… (Esc to cancel)" : "Press shortcut… (Esc to cancel)")
            : shortcutLabel
    }

    static func dismantleNSView(_: NSButton, coordinator: Coordinator) {
        coordinator.cancelRecording()
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: ShortcutRecorderButton
        weak var button: NSButton?
        private var monitor: Any?
        private var windowCloseObserver: NSObjectProtocol?
        /// Caps Lock held while Hyper Key is on (KeyFlow maps it to F18).
        private var hyperHeld = false

        var isMonitoring: Bool { monitor != nil }

        init(parent: ShortcutRecorderButton) {
            self.parent = parent
        }

        @objc func toggleRecording() {
            if monitor == nil { beginRecording() } else { finishRecording() }
        }

        private func beginRecording() {
            parent.onRecordingChanged(true)
            hyperHeld = false
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                guard let self else { return event }
                if event.keyCode == HyperKeySettings.keyCode, parent.purpose == .trigger {
                    hyperHeld = event.type == .keyDown
                    return nil
                }
                guard event.type == .keyDown else { return event }
                var modifiers = ModifierKeys(nsEventFlags: event.modifierFlags)
                if hyperHeld { modifiers.insert(.hyper) }
                switch ShortcutRecordingDecision.evaluate(
                    keyCode: event.keyCode,
                    modifiers: modifiers,
                    purpose: parent.purpose
                ) {
                case .cancel:
                    finishRecording()
                case let .capture(keyCode, modifiers):
                    parent.onCapture(keyCode, modifiers)
                    finishRecording()
                case let .reject(reason):
                    // Keep recording so the user can try again; the key is not typed anywhere.
                    parent.onReject(reason)
                }
                return nil
            }
            // A closed window can no longer deliver key events, so stop recording
            // instead of leaving every mapping paused behind it.
            if let window = button?.window {
                windowCloseObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.cancelRecording() }
                }
            }
        }

        func cancelRecording(notify: Bool = true) {
            finishRecording(notify: notify)
        }

        private func finishRecording(notify: Bool = true) {
            if let windowCloseObserver {
                NotificationCenter.default.removeObserver(windowCloseObserver)
                self.windowCloseObserver = nil
            }
            guard monitor != nil else { return }
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if notify { parent.onRecordingChanged(false) }
        }
    }
}

private extension ModifierKeys {
    init(nsEventFlags flags: NSEvent.ModifierFlags) {
        var value: ModifierKeys = []
        if flags.contains(.command) { value.insert(.command) }
        if flags.contains(.option) { value.insert(.option) }
        if flags.contains(.control) { value.insert(.control) }
        if flags.contains(.shift) { value.insert(.shift) }
        if flags.contains(.function) { value.insert(.function) }
        self = value
    }
}
