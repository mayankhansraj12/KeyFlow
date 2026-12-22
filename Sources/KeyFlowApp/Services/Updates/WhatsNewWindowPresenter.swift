import AppKit
import SwiftUI

/// Owns the single What's New window, which opens only when the user asks.
@MainActor
final class WhatsNewWindowPresenter: WhatsNewPresenting {
    private let version: String
    private let notes: ReleaseNotesDocument
    private var window: NSWindow?

    init(version: String, notes: ReleaseNotesDocument) {
        self.version = version
        self.notes = notes
    }

    func present() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let content = WhatsNewView(version: version, notes: notes) { [weak self] in self?.window?.orderOut(nil) }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: WhatsNewView.size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "What's New"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.contentViewController = NSHostingController(rootView: content)
        window.center()
        return window
    }
}
