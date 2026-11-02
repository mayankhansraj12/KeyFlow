import Foundation
import KeyFlowCore

/// How one screenshot request is carried out.
///
/// "Default Folder" means the folder macOS saves screenshot files to. When macOS
/// already writes a file there, no additional copy is made, so a screenshot never
/// lands twice in the same folder.
enum ScreenshotCopyPlan: Equatable {
    /// Post the system shortcut; macOS delivers the screenshot and no copy is needed.
    case systemShortcut
    /// Post the system shortcut, wait for macOS's file, then copy it into the folder.
    case copySystemFile(into: URL)
    /// Capture with `screencapture` into the folder, then deliver to the macOS target.
    case captureWithTool(into: URL)
    /// Post the system shortcut; the requested copy is impossible without Screen Recording.
    case systemShortcutWithoutCopy

    static func make(
        storage: ScreenshotStorageSettings,
        system: SystemScreenshotConfiguration,
        screenRecordingGranted: () -> Bool
    ) throws -> Self {
        guard storage.saveAdditionalCopy else { return .systemShortcut }
        let folder = try copyFolder(storage: storage, system: system)
        if system.target == .file, isSameFolder(folder, system.fileDirectory) {
            return .systemShortcut
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue
        else {
            throw ActionExecutionError.screenshotFolderUnavailable
        }
        guard system.target != .file else { return .copySystemFile(into: folder) }
        return screenRecordingGranted() ? .captureWithTool(into: folder) : .systemShortcutWithoutCopy
    }

    static func copyFolder(storage: ScreenshotStorageSettings, system: SystemScreenshotConfiguration) throws -> URL {
        switch storage.mode {
        case .systemDefault:
            return system.fileDirectory
        case .customFolder:
            guard let path = storage.customFolderPath?.trimmingCharacters(in: .whitespacesAndNewlines),
                !path.isEmpty
            else {
                throw ActionExecutionError.screenshotFolderUnavailable
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
    }

    static func isSameFolder(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.standardizedFileURL.resolvingSymlinksInPath().path
            == rhs.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

/// The one-line summary shown under the "Save file copy to" setting.
enum ScreenshotCopyStatus {
    static func describe(
        storage: ScreenshotStorageSettings,
        system: SystemScreenshotConfiguration,
        screenRecordingGranted: Bool
    ) -> String {
        let destination: String
        switch storage.mode {
        case .systemDefault:
            let directory = system.fileDirectory
            destination = "\(SystemScreenshotSettings.folderName(directory)) — \(directory.path)"
        case .customFolder:
            guard let path = storage.customFolderPath, !path.isEmpty else { return "File copy: No folder selected" }
            destination = path
        }
        if system.target == .file,
            let folder = try? ScreenshotCopyPlan.copyFolder(storage: storage, system: system),
            ScreenshotCopyPlan.isSameFolder(folder, system.fileDirectory)
        {
            return "No copy needed: macOS already saves screenshots to \(destination)"
        }
        guard system.target == .file || screenRecordingGranted else {
            return
                "File copy: \(destination). Needs Screen Recording permission while macOS sends screenshots to \(system.target.displayName)."
        }
        return "File copy: \(destination)"
    }
}
