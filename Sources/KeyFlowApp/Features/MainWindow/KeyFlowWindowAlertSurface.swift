import AppKit
import SwiftUI

/// Attaches configuration alerts as sheets to the KeyFlow window that is key.
///
/// Every KeyFlow window registers itself through `keyFlowWindow(_:alerts:)`,
/// which also tells the presenter when one becomes key, so an alert raised
/// while no KeyFlow window was key appears as soon as one is.
@MainActor
final class KeyFlowWindowAlertSurface: ConfigurationAlertSurface {
    private struct Registration {
        weak var window: NSWindow?
        let role: KeyFlowWindowRole
        let observation: any NSObjectProtocol
    }

    private var registrations: [ObjectIdentifier: Registration] = [:]
    private var openWindow: OpenWindowAction?
    var onKeyWindowChanged: (@MainActor () -> Void)?

    func register(_ window: NSWindow, role: KeyFlowWindowRole, openWindow: OpenWindowAction) {
        self.openWindow = openWindow
        for (identifier, registration) in registrations where registration.window == nil {
            NotificationCenter.default.removeObserver(registration.observation)
            registrations[identifier] = nil
        }
        let identifier = ObjectIdentifier(window)
        guard registrations[identifier] == nil else { return }
        let observation = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onKeyWindowChanged?() }
        }
        registrations[identifier] = Registration(window: window, role: role, observation: observation)
        if window.isKeyWindow { onKeyWindowChanged?() }
    }

    var keyWindowRole: KeyFlowWindowRole? {
        keyKeyFlowWindow?.role
    }

    func present(
        _ alert: ConfigurationAlert,
        completion: @escaping @MainActor (ConfigurationAlertResponse) -> Void
    ) -> Bool {
        guard let target = keyKeyFlowWindow else { return false }
        let panel = NSAlert()
        let text = AlertTextLayout.split(alert.message)
        panel.alertStyle = alert.source == .error ? .warning : .informational
        panel.messageText = text.title
        panel.informativeText = text.detail
        panel.addButton(withTitle: "OK")
        let offersMainWindow = alert.offersMainWindow && target.role == .auxiliary
        if offersMainWindow {
            panel.addButton(withTitle: "Open KeyFlow Window")
        }
        // A window that already shows a sheet queues this one behind it.
        panel.beginSheetModal(for: target.window) { response in
            MainActor.assumeIsolated {
                completion(
                    offersMainWindow && response == .alertSecondButtonReturn ? .showMainWindow : .dismissed
                )
            }
        }
        return true
    }

    func showMainWindow() {
        openWindow?(id: KeyFlowWindowID.main)
        NSApp?.unhide(nil)
        NSApp?.activate()
    }

    /// The key window, or the window a key sheet belongs to, when it is a
    /// registered KeyFlow window.
    private var keyKeyFlowWindow: (window: NSWindow, role: KeyFlowWindowRole)? {
        guard let application = NSApp, var window = application.keyWindow else { return nil }
        while let parent = window.sheetParent { window = parent }
        guard let registration = registrations[ObjectIdentifier(window)], registration.window === window else {
            return nil
        }
        return (window, registration.role)
    }
}

extension View {
    /// Registers the window showing this view as a KeyFlow window that can
    /// present configuration alerts.
    func keyFlowWindow(_ role: KeyFlowWindowRole, alerts: KeyFlowWindowAlertSurface) -> some View {
        modifier(KeyFlowWindowRegistration(role: role, alerts: alerts))
    }
}

private struct KeyFlowWindowRegistration: ViewModifier {
    let role: KeyFlowWindowRole
    let alerts: KeyFlowWindowAlertSurface
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.background(
            HostingWindowReader { [alerts, role, openWindow] window in
                alerts.register(window, role: role, openWindow: openWindow)
            }
            .frame(width: 0, height: 0)
        )
    }
}

/// Reports the window its view is placed in.
private struct HostingWindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow) -> Void

    func makeNSView(context _: Context) -> ReaderView {
        ReaderView(onWindow: onWindow)
    }

    func updateNSView(_ view: ReaderView, context _: Context) {
        view.onWindow = onWindow
    }

    final class ReaderView: NSView {
        var onWindow: @MainActor (NSWindow) -> Void

        init(onWindow: @escaping @MainActor (NSWindow) -> Void) {
            self.onWindow = onWindow
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { onWindow(window) }
        }
    }
}
