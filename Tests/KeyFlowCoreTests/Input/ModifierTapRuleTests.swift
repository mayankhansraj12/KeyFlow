import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Modifier-tap rules")
struct ModifierTapRuleTests {
    private func rule(
        _ key: ModifierTapKey = .rightCommand, count: Int? = 1, condition: ApplicationCondition? = nil
    ) -> Mapping {
        Mapping(
            name: "Tap", isEnabled: true,
            trigger: TriggerDefinition(kind: .modifierTap, keyCode: key.keyCode, tapCount: count),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"),
            applicationCondition: condition)
    }

    private func pressKeys(_ mutate: (inout Mapping) -> Void = { _ in }) -> Mapping {
        var mapping = Mapping(
            name: "Press", isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 38, modifiers: [.control, .option]),
            action: .init(kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 125, modifiers: [])),
            repeatsWhileHeld: true)
        mutate(&mapping)
        return mapping
    }

    @Test("Names say which side and how many taps, and every key has its own")
    func names() {
        #expect(TriggerDefinition.modifierTap(.rightCommand).displayName == "Tap Right ⌘")
        #expect(TriggerDefinition.modifierTap(.leftShift, count: 2).displayName == "Double-Tap Left ⇧")
        #expect(TriggerDefinition(kind: .modifierTap, keyCode: 63, tapCount: 1).displayName == "Modifier Tap")
        #expect(Set(ModifierTapKey.allCases.map(\.displayName)).count == 8)
        #expect(ModifierTapKey.leftControl.menuTitle == "Left ⌃ Control")
        #expect(Set(ModifierTapKey.allCases.map(\.keyCode)) == [54, 55, 56, 58, 59, 60, 61, 62])
        #expect(TriggerKind.allCases.filter(\.isKeyboardFamily) == [.keyboard, .modifierTap])
    }

    @Test("Only the eight modifiers, tapped once or twice, are accepted")
    func validation() {
        for key in ModifierTapKey.allCases {
            #expect(MappingValidator.validate(rule(key)).isEmpty)
            #expect(MappingValidator.validate(rule(key, count: 2)).isEmpty)
        }
        for keyCode in [nil, 63, 57, 40, 900] as [UInt16?] {
            var other = rule()
            other.trigger.keyCode = keyCode
            #expect(MappingValidator.validate(other) == [.invalidModifierTapKey])
        }
        for count in [nil, 0, 3, -1] as [Int?] {
            #expect(MappingValidator.validate(rule(count: count)) == [.invalidTapCount])
        }
        var chorded = rule()
        chorded.trigger.modifiers = [.shift]
        #expect(MappingValidator.validate(chorded) == [.invalidModifierTapKey])
        var gestureOnly = rule()
        gestureOnly.action = .init(kind: .volumeUp, value: "")
        #expect(MappingValidator.validate(gestureOnly) == [.keyboardShortcutRequiresApplication])
        for error in [MappingValidationError.invalidModifierTapKey, .invalidTapCount, .repeatRequiresReservedKeystroke]
        {
            #expect(error.errorDescription?.isEmpty == false)
        }
    }

    @Test("A tap and a double tap of one key conflict where their apps overlap; sides and chords don't")
    func conflicts() {
        let single = rule()
        let double = rule(count: 2)
        #expect(MappingCollectionValidator.conflictingMappingIDs(in: [single, double]) == [single.id, double.id])
        #expect(MappingCollectionValidator.conflictingMappingIDs(in: [single, rule(.leftCommand)]).isEmpty)
        var chord = pressKeys()
        chord.trigger.keyCode = single.trigger.keyCode
        #expect(MappingCollectionValidator.conflictingMappingIDs(in: [single, chord]).isEmpty)
        let inSafari = rule(count: 2, condition: .init(mode: .onlyIn, bundleIdentifiers: ["com.apple.Safari"]))
        #expect(MappingCollectionValidator.conflictingMappingIDs(in: [single, inSafari]).isEmpty)
        let alsoSafari = rule(condition: .init(mode: .onlyIn, bundleIdentifiers: ["COM.apple.safari"]))
        #expect(MappingCollectionValidator.conflictingMappingIDs(in: [inSafari, alsoSafari]).count == 2)
    }

    @Test("Repeat while held is valid only for a reserved chord that presses keys")
    func repeatValidation() {
        #expect(MappingValidator.validate(pressKeys()).isEmpty)
        let notReserved = pressKeys { $0.consumesKeyboardInput = false }
        #expect(MappingValidator.validate(notReserved) == [.repeatRequiresReservedKeystroke])
        let otherAction = pressKeys { $0.action = .init(kind: .toggleMute, value: "") }
        #expect(MappingValidator.validate(otherAction) == [.repeatRequiresReservedKeystroke])
        let tapped = pressKeys { $0.trigger = .modifierTap(.leftOption) }
        #expect(MappingValidator.validate(tapped) == [.repeatRequiresReservedKeystroke])
        let off = pressKeys {
            $0.consumesKeyboardInput = false
            $0.repeatsWhileHeld = false
        }
        #expect(MappingValidator.validate(off).isEmpty)
    }

    @Test("Finishing an edit keeps an allowed repeat and forgets one that no longer applies")
    func finishEdit() {
        let date = Date(timeIntervalSince1970: 1_000)
        var kept = pressKeys()
        kept.finishEdit(at: date)
        #expect(kept.repeatsWhileHeld == true)
        #expect(kept.updatedAt == date)
        for change in [
            { $0.consumesKeyboardInput = false }, { $0.trigger = .modifierTap(.leftShift) },
            { $0.action = .init(kind: .playPause, value: "") },
        ] as [(inout Mapping) -> Void] {
            var changed = pressKeys(change)
            changed.finishEdit(at: date)
            #expect(changed.repeatsWhileHeld == nil)
        }
    }

    @Test("Schema 28 files load unchanged, and the new fields are written only when set")
    func migrationAndCoding() throws {
        let json = """
            {"schemaVersion":28,"revision":1,"mappings":[{"id":"7B0C2F4E-1D3A-4F5B-9C8D-0E1F2A3B4C5D",
            "name":"Old","isEnabled":true,"trigger":{"kind":"keyboard","keyCode":40,"modifiers":35},
            "action":{"kind":"launchApplication","value":"com.apple.Safari"},"consumesKeyboardInput":true,
            "createdAt":0,"updatedAt":0}]}
            """
        let migrated = try ConfigurationMigrator.decode(Data(json.utf8), using: JSONDecoder())
        #expect(migrated.schemaVersion == 29)
        let old = try #require(migrated.mappings.first)
        #expect(old.trigger == TriggerDefinition(kind: .keyboard, keyCode: 40, modifiers: [.command, .option, .hyper]))
        #expect(old.trigger.tapCount == nil && old.repeatsWhileHeld == nil)
        let written = String(decoding: try JSONEncoder().encode(migrated), as: UTF8.self)
        #expect(!written.contains("tapCount") && !written.contains("repeatsWhileHeld"))

        let current = KeyFlowConfiguration(mappings: [rule(.leftOption, count: 2), pressKeys()])
        let decoded = try ConfigurationMigrator.decode(try JSONEncoder().encode(current), using: JSONDecoder())
        #expect(decoded.mappings.map(\.trigger) == current.mappings.map(\.trigger))
        #expect(decoded.mappings.map(\.repeatsWhileHeld) == [nil, true])
    }

    @Test("Imports tell a tap from a double tap, and treat the same key as already used")
    func importing() throws {
        func dispositions(_ exported: [Mapping], into current: [Mapping]) throws -> [ImportDisposition] {
            let data = try ConfigurationExporter.export(
                KeyFlowConfiguration(mappings: exported), sections: [.mappings], appVersion: "0.7.0")
            return try ConfigurationImportPlanner.plan(data, current: KeyFlowConfiguration(mappings: current))
                .mappingItems.map(\.disposition)
        }
        #expect(
            try dispositions([rule(), rule(count: 2), rule(.rightShift), rule(count: 5)], into: [rule()])
                == [.identical, .conflictingTrigger, .new, .unsupported])
        #expect(
            try dispositions([pressKeys(), pressKeys { $0.repeatsWhileHeld = nil }], into: [pressKeys()])
                == [.identical, .conflictingTrigger])
    }
}
