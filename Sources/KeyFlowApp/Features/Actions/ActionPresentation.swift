import Foundation
import KeyFlowCore

/// How an action reads in lists and summaries: a short title, a symbol, and
/// the application it opens when it opens one.
@MainActor
enum ActionPresentation {
    struct Summary: Equatable {
        let title: String
        let symbolName: String
        /// True while the action still needs its argument.
        let isIncomplete: Bool
    }

    static func summary(for action: ActionDefinition) -> Summary {
        let descriptor = ActionCatalog.descriptor(for: action.kind)
        let value = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch action.kind {
        case .launchApplication:
            let name = applicationName(for: value)
            return Summary(
                title: name.map { "Open \($0)" } ?? "Choose an App", symbolName: descriptor.symbolName,
                isIncomplete: value.isEmpty)
        case .sendKeystroke:
            return Summary(
                title: action.keyStroke.map { "Press \($0.localizedName)" } ?? "Record Keys to Press",
                symbolName: descriptor.symbolName, isIncomplete: action.keyStroke == nil)
        case .openLink:
            return Summary(
                title: value.isEmpty ? "Enter a Link" : "Open \(linkHost(value))", symbolName: descriptor.symbolName,
                isIncomplete: value.isEmpty)
        case .openFile:
            return Summary(
                title: value.isEmpty
                    ? "Choose a File or Folder" : "Open \(URL(fileURLWithPath: value).lastPathComponent)",
                symbolName: descriptor.symbolName, isIncomplete: value.isEmpty)
        case .mediaControl:
            let command = MediaCommand(rawValue: value)
            return Summary(
                title: command?.displayName ?? "Choose a Media Control",
                symbolName: command?.symbolName ?? descriptor.symbolName, isIncomplete: command == nil)
        case .systemControl:
            let command = SystemCommand(rawValue: value)
            return Summary(
                title: command?.displayName ?? "Choose a System Control",
                symbolName: command?.symbolName ?? descriptor.symbolName, isIncomplete: command == nil)
        case .insertText:
            let preview = action.value.count > 24 ? String(action.value.prefix(24)) + "…" : action.value
            return Summary(
                title: action.value.isEmpty ? "Enter Text to Insert" : "Insert “\(preview)”",
                symbolName: descriptor.symbolName, isIncomplete: action.value.isEmpty)
        case .runSequence:
            return Summary(
                title: UUID(uuidString: value) == nil ? "Choose a Sequence" : "Run Sequence",
                symbolName: descriptor.symbolName, isIncomplete: UUID(uuidString: value) == nil)
        case .windowLayout:
            let layout = WindowLayout(rawValue: value)
            return Summary(
                title: layout.map { "Move Window: \($0.displayName)" } ?? "Choose a Layout",
                symbolName: descriptor.symbolName, isIncomplete: layout == nil)
        case .runShortcut:
            return Summary(
                title: value.isEmpty ? "Choose a Shortcut" : "Run “\(value)”", symbolName: descriptor.symbolName,
                isIncomplete: value.isEmpty)
        case .openURL, .typeText, .volumeUp, .volumeDown, .toggleMute, .playPause, .captureScreenshot,
            .captureSelectionScreenshot, .windowSwitcher:
            return Summary(title: action.kind.displayName, symbolName: descriptor.symbolName, isIncomplete: false)
        }
    }

    /// The action a newly chosen kind starts with: a sensible default command,
    /// otherwise empty so the editor asks for the argument.
    static func initialAction(for kind: ActionKind) -> ActionDefinition {
        switch kind {
        case .mediaControl: ActionDefinition(kind: kind, value: MediaCommand.nextTrack.rawValue)
        case .systemControl: ActionDefinition(kind: kind, value: SystemCommand.lockScreen.rawValue)
        case .windowLayout: ActionDefinition(kind: kind, value: WindowLayout.leftHalf.rawValue)
        default: ActionDefinition(kind: kind, value: "")
        }
    }

    /// The host of a web link, or the whole link for other schemes.
    static func linkHost(_ value: String) -> String {
        guard let url = URL(string: value), let host = url.host(), !host.isEmpty else { return value }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func applicationName(for value: String) -> String? {
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("/") {
            return URL(fileURLWithPath: value).deletingPathExtension().lastPathComponent
        }
        return ApplicationSelectionCache.shared.selection(for: value)?.name ?? value
    }
}
