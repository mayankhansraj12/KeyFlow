import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Mapping validation regressions")
struct MappingValidationRegressionTests {
    private func shortcut(keyCode: UInt16, modifiers: ModifierKeys) -> Mapping {
        Mapping(
            name: "Open Safari",
            isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: keyCode, modifiers: modifiers),
            action: .init(kind: .launchApplication, value: "com.apple.Safari")
        )
    }

    @Test("KB-3: bare and Shift-only shortcuts fail validation")
    func bareShortcutsAreRejected() {
        let space = shortcut(keyCode: 49, modifiers: [])
        let shiftK = shortcut(keyCode: 40, modifiers: [.shift])
        let fnReturn = shortcut(keyCode: 36, modifiers: [.function, .shift])

        #expect(MappingValidator.validate(space) == [.shortcutRequiresModifier])
        #expect(MappingValidator.validate(shiftK) == [.shortcutRequiresModifier])
        #expect(MappingValidator.validate(fnReturn) == [.shortcutRequiresModifier])
        #expect(MappingValidationError.shortcutRequiresModifier.errorDescription?.contains("⌘, ⌃ or ⌥") == true)
    }

    @Test("KB-3: command, control and option shortcuts and bare function keys stay valid")
    func modifiedAndFunctionKeyShortcutsAreAccepted() {
        #expect(MappingValidator.validate(shortcut(keyCode: 40, modifiers: [.command])).isEmpty)
        #expect(MappingValidator.validate(shortcut(keyCode: 40, modifiers: [.control, .shift])).isEmpty)
        #expect(MappingValidator.validate(shortcut(keyCode: 49, modifiers: [.option])).isEmpty)
        for keyCode in KeyboardShortcutRules.functionKeyCodes {
            #expect(MappingValidator.validate(shortcut(keyCode: keyCode, modifiers: [])).isEmpty)
            #expect(MappingValidator.validate(shortcut(keyCode: keyCode, modifiers: [.function])).isEmpty)
        }
        #expect(KeyboardShortcutRules.functionKeyCodes.count == 20)
        #expect(KeyCodeNames.name(for: 105) == "F13")
        #expect(KeyCodeNames.name(for: 90) == "F20")
    }

    @Test("KB-3: an unrecorded shortcut reports only the missing key")
    func missingKeyDoesNotReportModifier() {
        let mapping = Mapping(
            name: "Open Safari",
            trigger: .init(kind: .keyboard),
            action: .init(kind: .launchApplication, value: "com.apple.Safari")
        )

        #expect(MappingValidator.validate(mapping) == [.missingKeyCode])
    }

    @Test("KB-3: stored bare-key mappings are left out of the runtime (fail closed)")
    func storedBareKeyMappingIsNotMatched() throws {
        let json = """
            {
              "id": "6F1E5C1A-6E0B-4C4F-9C3B-1A8E2D7B0001",
              "name": "Open Safari",
              "isEnabled": true,
              "trigger": {"kind": "keyboard", "keyCode": 49, "modifiers": 0},
              "action": {"kind": "launchApplication", "value": "com.apple.Safari"},
              "consumesKeyboardInput": true,
              "createdAt": 0,
              "updatedAt": 0
            }
            """
        let stored = try JSONDecoder().decode(Mapping.self, from: Data(json.utf8))
        let allowed = shortcut(keyCode: 49, modifiers: [.option])
        let snapshot = RuntimeSnapshot(configuration: .init(mappings: [stored, allowed]))

        #expect(snapshot.matchKeyboard(keyCode: 49, modifiers: []) == nil)
        #expect(snapshot.matchKeyboard(keyCode: 49, modifiers: [.option])?.id == allowed.id)
        #expect(snapshot.keyboardMappings.map(\.id) == [allowed.id])
    }

    @Test("KB-15: an empty URL reports only the missing value")
    func emptyURLReportsOneError() {
        for value in ["", "   "] {
            let mapping = Mapping(
                name: "Website",
                trigger: .init(kind: .fourFingerTap),
                action: .init(kind: .openURL, value: value)
            )
            #expect(MappingValidator.validate(mapping) == [.missingActionValue])
        }
    }

    @Test("KB-15: the URL scheme check is case-insensitive like the executor")
    func urlSchemeIsCaseInsensitive() {
        func errors(for value: String) -> [MappingValidationError] {
            MappingValidator.validate(
                Mapping(
                    name: "Website",
                    trigger: .init(kind: .fourFingerTap),
                    action: .init(kind: .openURL, value: value)
                )
            )
        }

        #expect(errors(for: "HTTPS://example.com").isEmpty)
        #expect(errors(for: "Http://example.com").isEmpty)
        #expect(errors(for: "ftp://example.com") == [.invalidURL])
        #expect(errors(for: "not a url") == [.invalidURL])
    }
}
