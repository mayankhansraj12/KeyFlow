import AppKit
import SwiftUI

/// Owns the single Software Update window. A scheduled check brings it to the
/// front without activating KeyFlow, so typing in another app is never
/// interrupted; Check for Updates activates it like any command.
@MainActor
final class SoftwareUpdateWindowPresenter: SoftwareUpdatePresenting {
    private let updates: SoftwareUpdateController
    private var window: NSWindow?

    init(updates: SoftwareUpdateController) {
        self.updates = updates
    }

    func present(activating: Bool) {
        let window = window ?? makeWindow()
        self.window = window
        if activating {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
    }

    func dismiss() {
        window?.orderOut(nil)
    }

    private func makeWindow() -> NSWindow {
        let content = SoftwareUpdatePromptView(updates: updates) { [weak self] in self?.dismiss() }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Software Update"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.contentViewController = NSHostingController(rootView: content)
        window.center()
        return window
    }
}
