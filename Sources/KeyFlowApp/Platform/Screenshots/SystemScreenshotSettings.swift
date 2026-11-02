import Foundation

enum SystemScreenshotTarget: Equatable, Sendable {
    case file
    case clipboard
    case preview
    case mail
    case messages

    var displayName: String {
        switch self {
        case .file: "a folder"
        case .clipboard: "Clipboard"
        case .preview: "Preview"
        case .mail: "Mail"
        case .messages: "Messages"
        }
    }
}

struct SystemScreenshotConfiguration: Equatable, Sendable {
    let target: SystemScreenshotTarget
    let fileDirectory: URL
    let description: String
    /// macOS holds a new file back while its floating thumbnail is visible.
    var showsFloatingThumbnail = true
    /// The file-name prefix macOS uses for screenshots ("Screenshot" unless customised).
    var fileNamePrefix = SystemScreenshotSettings.defaultFileNamePrefix
}

enum SystemScreenshotSettings {
    static let defaultFileNamePrefix = "Screenshot"
    private static let applicationID = "com.apple.screencapture"

    static func current(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> SystemScreenshotConfiguration {
        configuration(
            target: preference("target") as? String,
            location: preference("location") as? String,
            showsFloatingThumbnail: preference("show-thumbnail") as? Bool,
            fileNamePrefix: preference("name") as? String,
            homeDirectory: homeDirectory
        )
    }

    static func destinationDescription() -> String { current().description }

    static func configuration(
        target: String? = nil,
        location: String?,
        showsFloatingThumbnail: Bool? = nil,
        fileNamePrefix: String? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> SystemScreenshotConfiguration {
        let fileDirectory = resolvedFileDirectory(location: location, homeDirectory: homeDirectory)
        var configuration = baseConfiguration(target: target, fileDirectory: fileDirectory)
        configuration.showsFloatingThumbnail = showsFloatingThumbnail ?? true
        if let prefix = fileNamePrefix?.trimmingCharacters(in: .whitespacesAndNewlines), !prefix.isEmpty {
            configuration.fileNamePrefix = prefix
        }
        return configuration
    }

    private static func baseConfiguration(target: String?, fileDirectory: URL) -> SystemScreenshotConfiguration {
        switch target?.lowercased() {
        case "clipboard":
            return .init(
                target: .clipboard,
                fileDirectory: fileDirectory,
                description: "Clipboard — image remains ready to paste"
            )
        case "mail":
            return .init(target: .mail, fileDirectory: fileDirectory, description: "Mail — new message")
        case "messages":
            return .init(target: .messages, fileDirectory: fileDirectory, description: "Messages — new message")
        case "preview":
            return .init(target: .preview, fileDirectory: fileDirectory, description: "Preview — opens automatically")
        default:
            return .init(
                target: .file,
                fileDirectory: fileDirectory,
                description: "\(folderName(fileDirectory)) — \(fileDirectory.path)"
            )
        }
    }

    static func folderName(_ directory: URL) -> String {
        directory.lastPathComponent.isEmpty ? directory.path : directory.lastPathComponent
    }

    private static func preference(_ key: String) -> Any? {
        CFPreferencesCopyValue(
            key as CFString,
            applicationID as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
    }

    private static func resolvedFileDirectory(location: String?, homeDirectory: URL) -> URL {
        guard let location = location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty else {
            return homeDirectory.appendingPathComponent("Desktop", isDirectory: true).standardizedFileURL
        }
        let expandedPath: String
        if location == "~" {
            expandedPath = homeDirectory.path
        } else if location.hasPrefix("~/") {
            expandedPath = homeDirectory.appendingPathComponent(String(location.dropFirst(2))).path
        } else {
            expandedPath = location
        }
        return URL(fileURLWithPath: expandedPath, isDirectory: true).standardizedFileURL
    }
}
