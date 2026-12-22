import Foundation
import KeyFlowCore

/// What was typed in the Shortcuts page's search field. A shortcut matches
/// when every whitespace-separated term is found in it.
struct ShortcutSearchQuery: Equatable {
    private let terms: [String]
    /// Beside a modifier's name, a single character is a key: "command k" is
    /// ⌘K, not every ⌘ shortcut for an app that starts with K.
    private let charactersAreKeys: Bool

    init(_ text: String) {
        terms = text.split(whereSeparator: \.isWhitespace).map { ShortcutSearchContent.folded(String($0)) }
        charactersAreKeys = terms.contains(where: ShortcutSearchContent.isModifierName)
    }

    var isEmpty: Bool { terms.isEmpty }

    func matches(_ content: ShortcutSearchContent) -> Bool {
        terms.allSatisfy { term in
            charactersAreKeys && term.count == 1 ? content.hasKey(term) : content.contains(term)
        }
    }
}

/// Everything one shortcut can be found by, compared without regard to case
/// or diacritics: its texts, its keys as shown (⌘K) and in words, and its
/// status words.
struct ShortcutSearchContent: Equatable {
    /// Terms shorter than this match only the start of a word, so "on" finds
    /// shortcuts that are turned on, not every "Application".
    private static let anywhereMinimumLength = 3

    private let texts: [String]
    private let textWords: [String]
    private let modifiers: Set<Character>
    /// The keys without modifier symbols, such as "k" or "f5".
    private let keyNames: [String]
    /// Words matched from their start: spelled-out keys and the status.
    private let words: [String]

    /// `keys` is the display form of the recorded keys, or nil without any.
    init(texts: [String], keys: String?, statusWords: [String]) {
        self.texts = texts.map(Self.folded)
        textWords = self.texts.flatMap { text in
            text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let keys = Self.folded(keys ?? "")
        let symbols = keys.filter { Self.modifierWords[$0] != nil }
        modifiers = Set(symbols)
        keyNames = keys.filter { !symbols.contains($0) }.split(separator: " ").map(String.init)
        words =
            symbols.flatMap { Self.modifierWords[$0] ?? [] }
            + keyNames.flatMap { Self.keyWords[$0] ?? [] }
            + statusWords.map(Self.folded)
    }

    /// Whether one folded term is found in this shortcut.
    func contains(_ term: String) -> Bool {
        if hasKey(term) || hasChord(term) { return true }
        // One letter is a key, not the start of "command" or "shift".
        if term.count > 1, words.contains(where: { $0.hasPrefix(term) }) { return true }
        if term.count < Self.anywhereMinimumLength, term.allSatisfy(\.isASCII) {
            return textWords.contains { $0.hasPrefix(term) }
        }
        return texts.contains { $0.contains(term) }
    }

    /// Whether a key is called this or starts with it. One character names
    /// exactly that key, so F doesn't find F5.
    func hasKey(_ term: String) -> Bool {
        if term.count == 1 { return keyNames.contains(term) || modifiers.contains(Character(term)) }
        return keyNames.contains { $0.hasPrefix(term) }
    }

    /// Whether a folded term is a modifier's symbol or full name.
    static func isModifierName(_ term: String) -> Bool {
        term == "fn" || term == "function"
            || modifierWords.contains { symbol, names in term == String(symbol) || names.contains(term) }
    }

    /// Case and diacritics removed the same way in every region.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Matches a term with modifier symbols, in any order: ⌘K finds ⌥⌘K.
    private func hasChord(_ term: String) -> Bool {
        let symbols = term.filter { Self.modifierWords[$0] != nil }
        guard !symbols.isEmpty, modifiers.isSuperset(of: symbols) else { return false }
        let key = term.filter { !symbols.contains($0) }
        return key.isEmpty || hasKey(key)
    }

    private static let modifierWords: [Character: [String]] = [
        "✦": ["hyper"],
        "⌃": ["control", "ctrl"],
        "⌥": ["option", "alt"],
        "⇧": ["shift"],
        "⌘": ["command", "cmd"],
    ]

    /// Words for key names that show a symbol or an abbreviation.
    private static let keyWords: [String: [String]] = [
        "fn": ["function"],
        "↩": ["return", "enter"],
        "⇥": ["tab"],
        "⌫": ["delete", "backspace"],
        "esc": ["escape"],
        "←": ["left", "arrow"],
        "→": ["right", "arrow"],
        "↑": ["up", "arrow"],
        "↓": ["down", "arrow"],
    ]
}

extension ShortcutSearchContent {
    /// What a row of the Shortcuts page shows, plus the action's kind, the
    /// mapping's name, a trigger that isn't a key combination, and whether the
    /// switch is on.
    @MainActor
    init(mapping: Mapping, hasConflict: Bool) {
        let applications = mapping.applicationCondition?.bundleIdentifiers ?? []
        let status = ShortcutPresentation.status(for: mapping, hasConflict: hasConflict)
        self.init(
            texts: [
                ActionPresentation.summary(for: mapping.action).title,
                mapping.action.kind.displayName,
                mapping.name,
            ] + applications.map(ApplicationConditionPresentation.applicationName)
                + (mapping.trigger.kind == .keyboard ? [] : [mapping.trigger.kind.displayName]),
            keys: ShortcutPresentation.shortcutText(for: mapping),
            statusWords: status.badgeText.split(separator: " ").map(String.init) + [mapping.isEnabled ? "on" : "off"]
        )
    }
}
