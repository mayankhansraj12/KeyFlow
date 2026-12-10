import AppKit
import SwiftUI

/// Brings the main window forward the same way from every entry point, which
/// also works while KeyFlow runs as a menu-bar-only accessory app.
@MainActor
enum MainWindowOpener {
    static func open(using openWindow: OpenWindowAction) {
        // Unlike searching NSApp.windows, this recreates the singleton scene
        // after its last window has been closed.
        openWindow(id: KeyFlowWindowID.main)
        DispatchQueue.main.async {
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
