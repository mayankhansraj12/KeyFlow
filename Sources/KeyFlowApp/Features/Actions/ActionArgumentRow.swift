import AppKit
import KeyFlowCore
import SwiftUI
import UniformTypeIdentifiers

/// The control for one action's argument, chosen by the catalog.
struct ActionArgumentRow: View {
    let action: ActionDefinition
    let recording: KeyRecordingControl?
    let onChange: (ActionDefinition) -> Void
    @State private var localRecording = false
    @State private var linkDraft = ""
    @ObservedObject private var shortcuts = ShortcutLibraryStore.shared
    @Environment(\.availableSequences) private var sequences
    @State private var textDraft = ""

    var body: some View {
        switch ActionCatalog.descriptor(for: action.kind).argument {
        case .none:
            EmptyView()
        case .application:
            applicationRow
        case .keystroke:
            keystrokeRow
        case .link:
            linkRow
        case .file:
            fileRow
        case .mediaCommand:
            commandRow(MediaCommand.allCases.map { ($0.rawValue, $0.displayName, $0.symbolName) })
        case .systemCommand:
            commandRow(SystemCommand.allCases.map { ($0.rawValue, $0.displayName, $0.symbolName) })
        case .shortcut:
            shortcutRow
        case .windowLayout:
            commandRow(WindowLayout.allCases.map { ($0.rawValue, $0.displayName, "rectangle.split.2x1") })
        case .text:
            textRow
        case .sequence:
            sequenceRow
        }
    }

    private var applicationRow: some View {
        let selection = ApplicationSelectionCache.shared.selection(for: action.value)
        return SettingsRow("Application", detail: selection?.url.path ?? "Choose the app to open.") {
            HStack(spacing: KFSpacing.s) {
                ApplicationIconView(selection: selection, size: 20)
                Button(selection == nil ? "Choose App…" : "Change…") {
                    if let value = Self.chooseApplication() { update(value: value) }
                }
            }
        }
    }

    private var keystrokeRow: some View {
        SettingsRow("Keys", detail: "KeyFlow presses these keys once, then releases them.") {
            ShortcutRecorder(
                shortcutLabel: action.keyStroke?.localizedName ?? "Record Keys",
                purpose: .keystroke,
                isRecording: recording?.isRecording ?? localRecording,
                onRecordingChanged: { value in
                    if let recording { recording.setRecording(value) } else { localRecording = value }
                },
                onCapture: { keyCode, modifiers in
                    var updated = action
                    updated.keyStroke = KeyStroke(keyCode: keyCode, modifiers: modifiers)
                    onChange(updated)
                }
            )
            .frame(width: KFLayout.menuControlWidth)
        }
    }

    private var linkRow: some View {
        let isValid = ActionArgumentValidator.isOpenableLink(action.value)
        return SettingsRow(
            "Link",
            detail: action.value.isEmpty || isValid
                ? "Any web, mail, or app link. File and JavaScript links aren't allowed."
                : "Enter a complete link, such as https://example.com."
        ) {
            TextField("https://example.com", text: $linkDraft)
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .frame(width: KFLayout.menuControlWidth)
                .onAppear { linkDraft = action.value }
                .onSubmit { update(value: linkDraft.trimmingCharacters(in: .whitespacesAndNewlines)) }
                .onChange(of: linkDraft) { _, draft in
                    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if ActionArgumentValidator.isOpenableLink(trimmed) || trimmed.isEmpty { update(value: trimmed) }
                }
        }
    }

    private var fileRow: some View {
        SettingsRow(
            "File or folder",
            detail: action.value.isEmpty ? "Opens with its default app." : action.value
        ) {
            Button(action.value.isEmpty ? "Choose…" : "Change…") {
                if let path = Self.chooseFile() { update(value: path) }
            }
        }
    }

    private func commandRow(_ options: [(value: String, title: String, symbol: String)]) -> some View {
        SettingsRow("Command") {
            Picker("Command", selection: Binding(get: { action.value }, set: { update(value: $0) })) {
                ForEach(options, id: \.value) { option in
                    Label(option.title, systemImage: option.symbol).tag(option.value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: KFLayout.menuControlWidth, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var shortcutRow: some View {
        SettingsRow("Shortcut", detail: shortcutDetail) {
            HStack(spacing: KFSpacing.s) {
                if shortcuts.isMissing(action.value) {
                    StatusBadge("Missing", tone: .caution)
                }
                if shortcuts.names.isEmpty {
                    TextField("Shortcut name", text: Binding(get: { action.value }, set: { update(value: $0) }))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: KFLayout.menuControlWidth)
                } else {
                    Picker("Shortcut", selection: Binding(get: { action.value }, set: { update(value: $0) })) {
                        Text("Choose…").tag("")
                        ForEach(shortcutChoices, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: KFLayout.menuControlWidth, alignment: .trailing)
                }
            }
        }
        .onAppear { shortcuts.loadIfNeeded() }
    }

    private var shortcutChoices: [String] {
        let names = shortcuts.names
        return action.value.isEmpty || names.contains(action.value) ? names : [action.value] + names
    }

    private var shortcutDetail: String {
        if shortcuts.isMissing(action.value) {
            return "This shortcut is no longer in the Shortcuts app. Choose another, or restore it."
        }
        if case .unavailable = shortcuts.state {
            return "KeyFlow couldn't list your shortcuts. Type the shortcut's exact name."
        }
        return "Runs from the Shortcuts app. Its output is discarded."
    }

    private var textRow: some View {
        SettingsRow(
            "Text",
            detail: "Typed as if from the keyboard, up to 2,000 characters. It never uses the clipboard "
                + "and isn't typed while Secure Input is on."
        ) {
            TextField("Text to insert", text: $textDraft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .frame(width: KFLayout.menuControlWidth)
                .onAppear { textDraft = action.value }
                .onChange(of: textDraft) { _, draft in
                    update(value: String(draft.prefix(InsertTextChunker.maximumLength)))
                }
        }
    }

    private var sequenceRow: some View {
        let isMissing = UUID(uuidString: action.value).map { id in !sequences.contains { $0.id == id } } ?? false
        return SettingsRow(
            "Sequence",
            detail: isMissing
                ? "This sequence no longer exists. Choose another."
                : (sequences.isEmpty ? "Create a sequence on the Sequences page first." : nil)
        ) {
            HStack(spacing: KFSpacing.s) {
                if isMissing { StatusBadge("Missing", tone: .caution) }
                Picker("Sequence", selection: Binding(get: { action.value }, set: { update(value: $0) })) {
                    Text("Choose…").tag("")
                    ForEach(sequences) { Text($0.name).tag($0.id.uuidString) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: KFLayout.menuControlWidth, alignment: .trailing)
            }
        }
    }

    private func update(value: String) {
        guard value != action.value else { return }
        var updated = action
        updated.value = value
        onChange(updated)
    }

    static func chooseApplication() -> String? {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application"
        panel.prompt = "Choose Application"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
            let selection = ApplicationSelection.selection(for: url)
        else { return nil }
        return selection.bundleIdentifier ?? selection.url.path
    }

    static func chooseFile() -> String? {
        let panel = NSOpenPanel()
        panel.title = "Choose a File or Folder"
        panel.prompt = "Choose"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }
}
