import Foundation
import KeyFlowCore

enum ActionExecutionError: LocalizedError, Equatable {
    case unsupportedAction(ActionKind)
    case applicationNotFound
    case eventCreationFailed
    case interactiveGestureRequired
    case screenshotFolderUnavailable
    case screenshotFailed(Int32)
    case screenshotOutputUnavailable
    case screenshotShortcutDisabled
    case screenshotCopyRequiresScreenRecording
    case invalidArgument
    case fileNotFound

    var errorDescription: String? {
        switch self {
        case let .unsupportedAction(kind):
            "\(kind.displayName) is no longer supported as a one-shot action. Choose another action for this mapping."
        case .applicationNotFound: "The application could not be found. Use a bundle identifier or app path."
        case .eventCreationFailed: "macOS could not create a synthetic keyboard event."
        case .interactiveGestureRequired: "This action requires its interactive four-finger gesture."
        case .screenshotFolderUnavailable: "The selected screenshot folder is unavailable or is not a directory."
        case let .screenshotFailed(status): "The macOS screenshot tool failed with status \(status)."
        case .screenshotOutputUnavailable: "The screenshot was cancelled or did not produce an image."
        case .screenshotShortcutDisabled:
            "The macOS screenshot shortcut is turned off or has no key in System Settings › Keyboard › Keyboard Shortcuts › Screenshots, so no screenshot was taken."
        case .invalidArgument: "This action's setting is missing or invalid. Edit the action and try again."
        case .fileNotFound: "The file or folder no longer exists. Choose it again."
        case .screenshotCopyRequiresScreenRecording:
            "macOS took the screenshot, but the additional file copy was skipped: copying screenshots sent to Clipboard, Preview, Mail or Messages needs Screen Recording permission."
        }
    }
}
