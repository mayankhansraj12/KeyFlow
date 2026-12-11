import SwiftUI

/// Menu-bar commands of the main window: New Shortcut, Settings, Check for
/// Updates, a Go menu with ⌘1–⌘9, and help links.
struct KeyFlowCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let model: AppModel
    let navigator: MainWindowNavigator
    @ObservedObject var updates: SoftwareUpdateController

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Shortcut") {
                show(.shortcuts)
                model.addKeyboardMapping()
            }
            .keyboardShortcut("n", modifiers: [.command])
        }
        CommandGroup(replacing: .appInfo) {
            Button("About KeyFlow") { show(.about) }
        }
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updates.checkForUpdates() }
                .disabled(!updates.isAvailable)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { show(navigator.selection) }
                .keyboardShortcut(",", modifiers: [.command])
        }
        CommandMenu("Go") {
            ForEach(MainWindowView.availableSections) { section in
                if let digit = section.keyboardShortcutDigit {
                    Button(section.title) { show(section) }
                        .keyboardShortcut(KeyEquivalent(digit), modifiers: [.command])
                } else {
                    Button(section.title) { show(section) }
                }
            }
        }
        CommandGroup(replacing: .help) {
            if let supportURL = KeyFlowExternalLinks.supportURL {
                Link("KeyFlow Support", destination: supportURL)
            }
            if let privacyURL = KeyFlowExternalLinks.privacyPolicyURL {
                Link("Privacy Policy", destination: privacyURL)
            }
        }
    }

    private func show(_ section: MainSection) {
        navigator.show(section)
        MainWindowOpener.open(using: openWindow)
    }
}
