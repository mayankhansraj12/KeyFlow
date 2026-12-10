import Foundation
import KeyFlowCore

/// Words and symbols for an updater state, shared by the update window, the
/// Updates settings tab, and the menu-bar menu.
struct SoftwareUpdatePresentation: Equatable {
    let title: String
    let message: String
    let systemImage: String

    init(state: SoftwareUpdateState, installedVersion: String) {
        switch state {
        case let .unavailable(reason):
            title = "Updates Unavailable"
            message = reason
            systemImage = "exclamationmark.circle"
        case .idle:
            title = "Software Update"
            message = "Check for Updates looks for a newer KeyFlow release on GitHub."
            systemImage = "arrow.triangle.2.circlepath"
        case .checking:
            title = "Checking for Updates…"
            message = "Looking for a newer KeyFlow release on GitHub."
            systemImage = "arrow.triangle.2.circlepath"
        case .upToDate:
            title = "KeyFlow Is Up to Date"
            message = "KeyFlow \(installedVersion) is the newest version available."
            systemImage = "checkmark.circle"
        case let .available(manifest):
            title = "A New Version of KeyFlow Is Available"
            message = "KeyFlow \(manifest.version) is available — you have \(installedVersion)."
            systemImage = "arrow.down.circle"
        case let .downloading(manifest, progress):
            title = "Downloading KeyFlow \(manifest.version)…"
            message = "\(Int((progress * 100).rounded()))% downloaded. The update is verified before it is installed."
            systemImage = "arrow.down.circle"
        case let .readyToInstall(manifest):
            title = "KeyFlow \(manifest.version) Is Ready to Install"
            message = "The update was downloaded and verified. KeyFlow relaunches to finish installing it."
            systemImage = "arrow.down.circle.fill"
        case let .installing(manifest):
            title = "Installing KeyFlow \(manifest.version)…"
            message = "Replacing the application. Your settings are not changed."
            systemImage = "gearshape.arrow.triangle.2.circlepath"
        case let .installed(manifest):
            title = "Relaunch to Finish Updating"
            message =
                "KeyFlow \(manifest.version) is installed. It starts the next time KeyFlow launches, or now if you relaunch."
            systemImage = "checkmark.circle.fill"
        case let .requiresNewerSystem(manifest):
            title = "Update Requires a Newer macOS"
            message =
                "KeyFlow \(manifest.version) requires macOS \(manifest.minimumSystemVersion) or later. KeyFlow \(installedVersion) keeps working on this Mac."
            systemImage = "exclamationmark.triangle"
        case let .failed(reason):
            title = "Update Failed"
            message = reason
            systemImage = "exclamationmark.triangle"
        }
    }

    /// Release notes as Markdown, or nil when the state has none to show.
    static func releaseNotes(for state: SoftwareUpdateState) -> AttributedString? {
        guard let manifest = state.manifest else { return nil }
        if case .requiresNewerSystem = state { return nil }
        let notes = manifest.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !notes.isEmpty else { return nil }
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: notes, options: options)) ?? AttributedString(notes)
    }

    /// The menu-bar item shown while an update needs the user, if any.
    static func menuItemTitle(for state: SoftwareUpdateState) -> String? {
        switch state {
        case let .available(manifest), let .readyToInstall(manifest):
            "Update Available: KeyFlow \(manifest.version)…"
        case let .installed(manifest):
            "Relaunch to Finish Updating to \(manifest.version)"
        default:
            nil
        }
    }

    static func lastCheckedDescription(_ date: Date?) -> String {
        guard let date else { return "Never" }
        return date.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }
}
