import Testing

@testable import KeyFlowCore

@Suite("Key names")
struct KeyCodeNamesTests {
    private let french: [UInt16: String] = [0: "Q", 12: "A", 18: "&"]

    @Test("Printable keys take their name from the layout; keys it doesn't describe keep the US name")
    func layoutNames() {
        #expect(KeyCodeNames.name(for: 0, layout: french) == "Q")
        #expect(KeyCodeNames.name(for: 12, layout: french) == "A")
        #expect(KeyCodeNames.name(for: 18, layout: french) == "&")
        #expect(KeyCodeNames.name(for: 40, layout: french) == "K")
        #expect(KeyCodeNames.name(for: 0) == "A")
        #expect(KeyCodeNames.name(for: 0, layout: [:]) == "A")
    }

    @Test("Keys that type no visible character keep their fixed names on every layout")
    func fixedNames() {
        let fixed: [(UInt16, String)] = [
            (36, "↩"), (48, "⇥"), (49, "Space"), (51, "⌫"), (53, "Esc"), (96, "F5"), (123, "←"), (117, "⌦"),
            (83, "Keypad 1"), (115, "Home"),
        ]
        for (keyCode, name) in fixed {
            #expect(KeyCodeNames.name(for: keyCode, layout: [keyCode: "x"]) == name)
        }
        #expect(KeyCodeNames.name(for: 127, layout: [127: "x"]) == "Key 127")
    }

    @Test("Characters are shown in uppercase unless that changes their length; invisible ones aren't shown")
    func displayCharacters() {
        #expect(KeyCodeNames.displayCharacter("a") == "A")
        #expect(KeyCodeNames.displayCharacter("é") == "É")
        #expect(KeyCodeNames.displayCharacter("ß") == "ß")
        #expect(KeyCodeNames.displayCharacter("&") == "&")
        for invisible in ["", " ", "\t", "\u{1B}", "\u{A0}"] {
            #expect(KeyCodeNames.displayCharacter(invisible) == nil)
        }
    }

    @Test("Triggers and keystrokes use the given key names, and modifier taps don't")
    func displayNames() {
        let name: (UInt16) -> String = { KeyCodeNames.name(for: $0, layout: french) }
        let trigger = TriggerDefinition(kind: .keyboard, keyCode: 0, modifiers: [.command, .option])
        #expect(trigger.displayName(keyName: name) == "⌥⌘Q")
        #expect(trigger.displayName == "⌥⌘A")
        #expect(KeyStroke(keyCode: 12, modifiers: [.command]).displayName(keyName: name) == "⌘A")
        #expect(KeyStroke(keyCode: 12, modifiers: [.command]).displayName == "⌘Q")
        #expect(TriggerDefinition.modifierTap(.rightCommand).displayName(keyName: name) == "Tap Right ⌘")
        #expect(TriggerDefinition(kind: .keyboard).displayName(keyName: name) == "Record a shortcut")
    }
}
