import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Shortcut search")
struct ShortcutSearchTests {
    /// An application that isn't installed, so its name is its identifier.
    private static let missingApplication = "test.keyflow.Éditeur"

    private func shortcut(
        _ kind: ActionKind = .mediaControl,
        value: String = MediaCommand.nextTrack.rawValue,
        name: String = "Next Track",
        keyCode: UInt16? = 40,
        modifiers: ModifierKeys = [.option, .command],
        isEnabled: Bool = true,
        condition: ApplicationCondition? = nil
    ) -> Mapping {
        Mapping(
            name: name,
            isEnabled: isEnabled,
            trigger: TriggerDefinition(kind: .keyboard, keyCode: keyCode, modifiers: modifiers),
            action: ActionDefinition(kind: kind, value: value),
            applicationCondition: condition
        )
    }

    private func finds(_ text: String, _ mapping: Mapping, hasConflict: Bool = false) -> Bool {
        ShortcutSearchQuery(text).matches(ShortcutSearchContent(mapping: mapping, hasConflict: hasConflict))
    }

    @Test("A query of only spaces searches for nothing")
    func emptyQuery() {
        #expect(ShortcutSearchQuery("").isEmpty)
        #expect(ShortcutSearchQuery("  \t ").isEmpty)
        #expect(!ShortcutSearchQuery(" k ").isEmpty)
    }

    @Test("The action title, action kind, and mapping name are found, ignoring case and diacritics")
    func texts() {
        let track = shortcut(name: "Skip Café Song")
        #expect(finds("next", track))
        #expect(finds("RACK", track))
        #expect(finds("media control", track))
        #expect(finds("cafe", track))
        #expect(finds("CAFÉ", track))
        #expect(!finds("previous", track))
    }

    @Test("Every term must match, in any order and across what the shortcut says")
    func everyTerm() {
        let track = shortcut()
        #expect(finds("track next", track))
        #expect(finds("  media   command\tk ", track))
        #expect(!finds("next safari", track))
    }

    @Test("Keys are found in display form, with modifiers in any order")
    func displayedKeys() {
        let track = shortcut()
        #expect(finds("⌥⌘K", track))
        #expect(finds("⌘⌥k", track))
        #expect(finds("⌘K", track))
        #expect(finds("⌘", track))
        #expect(!finds("⇧⌘K", track))
        #expect(!finds("⌘L", track))
        #expect(finds("→", shortcut(keyCode: 124)))
    }

    @Test("Keys are found in words, including common other names")
    func spelledKeys() {
        let track = shortcut()
        #expect(finds("command k", track))
        #expect(finds("cmd", track))
        #expect(finds("option", track))
        #expect(finds("alt", track))
        #expect(!finds("shift", track))
        #expect(!finds("hyper", track))
        #expect(!finds("command l", track))
        #expect(finds("hyper shift", shortcut(modifiers: [.hyper, .shift])))
        #expect(finds("control", shortcut(name: "x", modifiers: [.control])))
        #expect(finds("function f5", shortcut(keyCode: 96, modifiers: [.function])))
        #expect(finds("return", shortcut(keyCode: 36)))
        #expect(finds("escape", shortcut(keyCode: 53)))
        #expect(finds("space", shortcut(keyCode: 49)))
        #expect(finds("left arrow", shortcut(keyCode: 123)))
    }

    @Test("One letter is exactly that key, not the start of a modifier's name or a longer key")
    func singleLetters() {
        let mute = shortcut(.toggleMute, value: "", name: "Mute")
        #expect(!finds("c", mute))
        #expect(!finds("o", mute))
        #expect(finds("k", mute))
        #expect(!finds("f", shortcut(keyCode: 96)))
        #expect(!finds("⌘F", shortcut(keyCode: 96)))
        #expect(finds("⌘F5", shortcut(keyCode: 96)))
    }

    @Test("Beside a modifier, one letter is a key; elsewhere it also starts a word")
    func lettersBesideModifiers() {
        let track = shortcut()
        #expect(finds("next t", track))
        #expect(!finds("command t", track))
        #expect(!finds("⌘ t", track))
        #expect(finds("⌘ k", track))
        #expect(finds("command ⌥", track))
        #expect(!finds("command c", track))
        #expect(finds("command c", shortcut(keyCode: 8)))
    }

    @Test("A shortcut without keys isn't found by keys")
    func missingKeys() {
        let new = shortcut(keyCode: nil, modifiers: [])
        #expect(!finds("⌘", new))
        #expect(!finds("command", new))
        #expect(!finds("record", new))
        #expect(finds("set up", new))
    }

    @Test("Modifier taps are found by the word, the side, and the key; chords aren't")
    func modifierTaps() {
        var tap = shortcut()
        tap.trigger = .modifierTap(.rightCommand)
        var doubleTap = shortcut()
        doubleTap.trigger = .modifierTap(.leftShift, count: 2)
        for text in ["tap", "right", "tap command", "⌘"] { #expect(finds(text, tap)) }
        for text in ["tap", "double", "left shift", "modifier"] { #expect(finds(text, doubleTap)) }
        #expect(!finds("left", tap))
        #expect(!finds("double", tap))
        #expect(!finds("tap", shortcut()))
    }

    @Test("On and off match the switch, not words that contain them")
    func statusWords() {
        let application = shortcut(.launchApplication, value: Self.missingApplication, name: "Open Application")
        var off = application
        off.isEnabled = false
        #expect(finds("on", application))
        #expect(!finds("off", application))
        #expect(finds("off", off))
        #expect(!finds("on", off))
        #expect(finds("conflict", application, hasConflict: true))
        #expect(finds("on", application, hasConflict: true))
        #expect(!finds("conflict", application))
    }

    @Test("Every app in the condition is found by the name the row's label uses")
    func conditionApplications() throws {
        let condition = ApplicationCondition(
            mode: .exceptIn, bundleIdentifiers: ["com.apple.finder", Self.missingApplication])
        let track = shortcut(condition: condition)
        let label = try #require(ApplicationConditionPresentation.label(for: condition))
        let finder = ApplicationConditionPresentation.applicationName(for: "com.apple.finder")
        #expect(label.contains(finder))
        #expect(finds(finder, track))
        #expect(finds("editeur", track))
        #expect(!finds(finder, shortcut()))
    }
}

@MainActor
@Suite("Shortcut list state")
struct ShortcutListStateTests {
    private let shortcuts = ["Alpha", "Beta", "Gamma"].map { name in
        Mapping(name: name, trigger: TriggerDefinition(kind: .keyboard, keyCode: 40, modifiers: [.command]))
    }

    private func content(_ mapping: Mapping) -> ShortcutSearchContent {
        ShortcutSearchContent(texts: [mapping.name], keys: nil, statusWords: [])
    }

    private func names(_ state: ShortcutListState, in shortcuts: [Mapping]? = nil) -> [String] {
        state.visible(in: shortcuts ?? self.shortcuts, content: content).map(\.name)
    }

    private func selection(_ id: UUID?, listed: [Mapping]? = nil) -> ShortcutListState.Selection {
        .init(selectedID: id, listedIDs: (listed ?? shortcuts).map(\.id))
    }

    @Test("Searching filters in the user's order, and spaces alone show everything")
    func filtering() {
        var state = ShortcutListState()
        #expect(names(state) == ["Alpha", "Beta", "Gamma"])
        state.search(for: "  ", in: shortcuts, content: content)
        #expect(!state.isSearching)
        #expect(names(state) == ["Alpha", "Beta", "Gamma"])
        state.search(for: "mma", in: shortcuts, content: content)
        #expect(state.isSearching)
        #expect(names(state) == ["Gamma"])
        state.search(for: "zzz", in: shortcuts, content: content)
        #expect(names(state).isEmpty)
    }

    @Test("Adding a shortcut clears the search and expands the new row")
    func adding() {
        var state = ShortcutListState(searchText: "alpha", expandedID: shortcuts[0].id)
        state.showAdded(shortcuts[2].id)
        #expect(state.searchText.isEmpty)
        #expect(state.expandedID == shortcuts[2].id)
        #expect(names(state) == ["Alpha", "Beta", "Gamma"])
    }

    @Test("A selection that jumps to a hidden row clears the search; to a visible row it doesn't")
    func selectionJumps() {
        var hidden = ShortcutListState(searchText: "alpha")
        hidden.follow(selection(shortcuts[1].id), from: selection(nil), visibleIDs: [shortcuts[0].id])
        #expect(hidden.searchText.isEmpty)
        #expect(hidden.expandedID == shortcuts[1].id)

        var visible = ShortcutListState(searchText: "alpha")
        visible.follow(selection(shortcuts[0].id), from: selection(nil), visibleIDs: [shortcuts[0].id])
        #expect(visible.searchText == "alpha")
        #expect(visible.expandedID == shortcuts[0].id)
    }

    @Test("Only a selection of another listed shortcut expands a row")
    func unrelatedSelections() {
        let start = ShortcutListState(searchText: "alpha")
        var state = start
        state.follow(selection(shortcuts[1].id), from: selection(shortcuts[1].id), visibleIDs: [])
        state.follow(selection(UUID()), from: selection(nil), visibleIDs: [])
        state.follow(selection(nil), from: selection(shortcuts[1].id), visibleIDs: [])
        #expect(state == start)
    }

    @Test("Deleting a shortcut while searching keeps the search")
    func deletingKeepsSearch() {
        let remaining = Array(shortcuts.dropLast())
        var state = ShortcutListState(searchText: "gamma")
        state.follow(
            selection(shortcuts[0].id, listed: remaining), from: selection(shortcuts[2].id), visibleIDs: [])
        #expect(state.searchText == "gamma")
        #expect(state.expandedID == nil)
    }

    @Test("A row opened during a search stays while it is edited, until it closes or the search changes")
    func editedRowStays() {
        var edited = shortcuts
        edited[0].name = "Renamed"
        var state = ShortcutListState()
        state.search(for: "alpha", in: shortcuts, content: content)
        #expect(names(state, in: edited).isEmpty)
        state.toggle(shortcuts[0].id)
        #expect(names(state, in: edited) == ["Renamed"])
        state.toggle(shortcuts[0].id)
        #expect(names(state, in: edited).isEmpty)

        state.toggle(shortcuts[0].id)
        state.search(for: "alp", in: shortcuts, content: content)
        #expect(names(state, in: edited) == ["Renamed"])
        state.search(for: "beta", in: edited, content: content)
        #expect(names(state, in: edited) == ["Beta"])
        #expect(state.expandedID == shortcuts[0].id)
    }
}
