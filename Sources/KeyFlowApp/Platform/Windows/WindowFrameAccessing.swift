import Foundation
import KeyFlowCore

/// The focused window of the frontmost app, as Accessibility sees it.
struct FocusedWindow: @unchecked Sendable {
    /// Stable for the window's lifetime; used for size cycling and Restore.
    let identity: Int
    let frame: LayoutRect
    let isFullScreen: Bool
    let isResizable: Bool
    /// The underlying Accessibility element, opaque to callers.
    let handle: AnyObject?
}

/// One display's full and visible areas in top-left-origin global points.
struct ScreenGeometry: Equatable, Sendable {
    let frame: LayoutRect
    let visibleFrame: LayoutRect
}

enum WindowLayoutError: LocalizedError, Equatable {
    case noFocusedWindow
    case fullScreen
    case notResizable
    case nothingToRestore
    case noOtherDisplay
    case failed

    var errorDescription: String? {
        switch self {
        case .noFocusedWindow: "There's no window to move. Click a window, then try again."
        case .fullScreen: "Full-screen windows can't be moved. Exit full screen first."
        case .notResizable: "This window can't be resized or moved."
        case .nothingToRestore: "KeyFlow hasn't moved this window, so there's nothing to restore."
        case .noOtherDisplay: "There's only one display."
        case .failed: "The app didn't accept the new window position."
        }
    }
}

/// Reads and writes the focused window's frame. Called off the main thread.
protocol WindowFrameAccessing: Sendable {
    func focusedWindow(processIdentifier: pid_t) throws -> FocusedWindow
    /// Applies `frame` and returns the frame the app actually accepted.
    func setFrame(_ frame: LayoutRect, of window: FocusedWindow) throws -> LayoutRect
}
