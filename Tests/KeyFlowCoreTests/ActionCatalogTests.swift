import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Action library catalog and validation")
struct ActionCatalogTests {
    private func keyboardMapping(_ action: ActionDefinition) -> Mapping {
        Mapping(
            name: "Rule",
            isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 40, modifiers: [.command, .option]),
            action: action
        )
    }

    @Test("Every kind has one descriptor, and the trigger families are pinned")
    func familyMatrix() {
        #expect(Set(ActionCatalog.descriptors.map(\.kind)) == Set(ActionKind.allCases))
        #expect(ActionCatalog.descriptors.count == ActionKind.allCases.count)
        #expect(
            ActionCatalog.actions(for: .keyboard) == [
                .launchApplication, .openFile, .openLink, .sendKeystroke, .insertText, .windowLayout, .playPause,
                .mediaControl,
                .toggleMute,
                .systemControl, .captureScreenshot, .captureSelectionScreenshot, .runShortcut, .runSequence,
            ]
        )
        #expect(ActionCatalog.actions(for: .continuousGesture) == [.volumeUp, .volumeDown])
        #expect(ActionCatalog.actions(for: .windowSwitcherGesture) == [.windowSwitcher])
        #expect(ActionCatalog.descriptor(for: .openURL).isRetired)
        #expect(ActionCatalog.descriptor(for: .typeText).isRetired)
        #expect(!ActionCatalog.allows(.windowSwitcher, in: .keyboard))
        #expect(ActionCategory.allCases.allSatisfy { !$0.displayName.isEmpty })
    }

    @Test("Keyboard shortcuts accept every library action with a valid argument")
    func keyboardAcceptsLibrary() {
        let valid: [ActionDefinition] = [
            .init(kind: .launchApplication, value: "com.apple.Safari"),
            .init(kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 9, modifiers: [.command, .shift])),
            .init(kind: .openLink, value: "https://example.com/path?q=1"),
            .init(kind: .openLink, value: "mailto:someone@example.com"),
            .init(kind: .openFile, value: "/Users/someone/Documents"),
            .init(kind: .mediaControl, value: MediaCommand.nextTrack.rawValue),
            .init(kind: .systemControl, value: SystemCommand.lockScreen.rawValue),
            .init(kind: .runShortcut, value: "Morning Routine"),
            .init(kind: .toggleMute, value: ""),
            .init(kind: .captureSelectionScreenshot, value: ""),
        ]
        for action in valid {
            #expect(MappingValidator.validate(keyboardMapping(action)).isEmpty, "\(action.kind)")
        }
    }

    @Test("Invalid arguments are reported with a specific error")
    func argumentErrors() {
        let cases: [(ActionDefinition, MappingValidationError)] = [
            (.init(kind: .sendKeystroke, value: ""), .missingKeystroke),
            (
                .init(kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 55, modifiers: [])),
                .invalidKeystroke
            ),
            (
                .init(kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 200, modifiers: [])),
                .invalidKeystroke
            ),
            (.init(kind: .openLink, value: "file:///etc/hosts"), .invalidLink),
            (.init(kind: .openLink, value: "javascript:alert(1)"), .invalidLink),
            (
                .init(kind: .openLink, value: "https://example.com/" + String(repeating: "a", count: 2_048)),
                .invalidLink
            ),
            (.init(kind: .openLink, value: "not a link"), .invalidLink),
            (.init(kind: .openFile, value: "Documents/file.txt"), .invalidFilePath),
            (.init(kind: .mediaControl, value: "louder"), .invalidCommand),
            (.init(kind: .systemControl, value: "reboot"), .invalidCommand),
            (.init(kind: .runShortcut, value: "  "), .missingActionValue),
            (
                .init(kind: .toggleMute, value: "", keyStroke: KeyStroke(keyCode: 1, modifiers: [])),
                .unexpectedKeystroke
            ),
        ]
        for (action, error) in cases {
            #expect(MappingValidator.validate(keyboardMapping(action)).contains(error), "\(action.kind) \(error)")
        }
        #expect(
            MappingValidator.validate(keyboardMapping(.init(kind: .windowSwitcher, value: "")))
                .contains(.keyboardShortcutRequiresApplication)
        )
        #expect(MappingValidationError.invalidLink.errorDescription?.isEmpty == false)
    }

    @Test("Actions without a keystroke encode exactly as before; keystrokes round-trip")
    func encoding() throws {
        let plain = ActionDefinition(kind: .launchApplication, value: "com.apple.Safari")
        let plainJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any]
        #expect(plainJSON?.keys.sorted() == ["kind", "value"])

        let keys = ActionDefinition(
            kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 9, modifiers: [.command]))
        let decoded = try JSONDecoder().decode(ActionDefinition.self, from: JSONEncoder().encode(keys))
        #expect(decoded == keys)
        #expect(keys.keyStroke?.displayName == "⌘V")

        let gestureAction = CustomGestureAction.supported(keys)
        let gestureDecoded = try JSONDecoder().decode(
            CustomGestureAction.self, from: JSONEncoder().encode(gestureAction))
        #expect(gestureDecoded == gestureAction)
    }

    @Test("A schema 24 file migrates forward without rewriting its rules")
    func schemaTwentyFourMigrates() throws {
        let data = Data(
            """
            {"schemaVersion":24,"revision":4,"mappings":[{"id":"7B0C2F4E-1D3A-4F5B-9C8D-0E1F2A3B4C5D",
            "name":"Open Safari","isEnabled":true,"trigger":{"kind":"keyboard","keyCode":40,"modifiers":3},
            "action":{"kind":"launchApplication","value":"com.apple.Safari"},"consumesKeyboardInput":true,
            "createdAt":0,"updatedAt":0}]}
            """.utf8)
        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())
        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(
            migrated.mappings.first?.action == ActionDefinition(kind: .launchApplication, value: "com.apple.Safari"))
        #expect(migrated.mappings.first?.action.keyStroke == nil)
    }

    @Test("Custom gestures accept library actions and report argument problems")
    func gestureCompatibility() {
        #expect(
            CustomGestureActionCatalog.validate(
                .init(kind: .runShortcut, value: "Focus"), activation: .discrete) == nil)
        #expect(
            CustomGestureActionCatalog.validate(.init(kind: .openLink, value: "file:///x"), activation: .discrete)
                == .invalidArgument(.invalidLink))
        #expect(
            CustomGestureActionCatalog.validate(.init(kind: .sendKeystroke, value: ""), activation: .continuousOneAxis)
                == .incompatibleActivation(action: .sendKeystroke, activation: .continuousOneAxis))
        #expect(CustomGestureCompiler.placeholderAction(for: .discrete).kind == .playPause)
    }

    @Test("Argument labels and examples exist for every library action")
    func presentationText() {
        for kind in ActionKind.allCases {
            #expect(!kind.displayName.isEmpty)
            #expect(!kind.valueLabel.isEmpty)
        }
        #expect(MediaCommand.allCases.allSatisfy { !$0.displayName.isEmpty && !$0.symbolName.isEmpty })
        #expect(SystemCommand.allCases.allSatisfy { !$0.displayName.isEmpty && !$0.symbolName.isEmpty })
        #expect(ActionKind.openFile.example.hasPrefix("/"))
    }
}
