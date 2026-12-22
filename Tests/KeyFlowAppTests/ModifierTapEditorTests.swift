import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Modifier-tap shortcut editing")
struct ModifierTapEditorTests {
    private func tapShortcut(count: Int = 1) -> Mapping {
        Mapping(
            name: "Open Safari", isEnabled: true, trigger: .modifierTap(.rightOption, count: count),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"))
    }

    @Test("Choosing a tap picks a key, changing the count keeps it, and going back to keys starts empty")
    func styles() {
        let keys = TriggerDefinition(kind: .keyboard, keyCode: 38, modifiers: [.command])
        #expect(ShortcutTriggerStyle(keys) == .keys)
        #expect(ShortcutTriggerStyle.keys.applied(to: keys) == keys)
        let tap = ShortcutTriggerStyle.tap.applied(to: keys)
        #expect(tap == .modifierTap(.rightCommand, count: 1))
        #expect(ShortcutTriggerStyle(tap) == .tap)
        let doubled = ShortcutTriggerStyle.doubleTap.applied(to: .modifierTap(.leftShift))
        #expect(doubled == .modifierTap(.leftShift, count: 2))
        #expect(ShortcutTriggerStyle(doubled) == .doubleTap)
        #expect(ShortcutTriggerStyle.tap.applied(to: doubled) == .modifierTap(.leftShift, count: 1))
        #expect(ShortcutTriggerStyle.keys.applied(to: doubled) == TriggerDefinition(kind: .keyboard))
        #expect(Set(ShortcutTriggerStyle.allCases.map(\.title)).count == 3)
    }

    @Test("A tap reads as ready with its key named, and a conflict explains the one-gesture rule")
    func presentation() {
        #expect(ShortcutPresentation.status(for: tapShortcut(), hasConflict: false) == .on)
        #expect(ShortcutPresentation.shortcutText(for: tapShortcut()) == "Tap Right ⌥")
        #expect(ShortcutPresentation.shortcutText(for: tapShortcut(count: 2)) == "Double-Tap Right ⌥")
        #expect(ShortcutPresentation.canOpenNow(tapShortcut(), hasConflict: false))
        let conflict = ShortcutPresentation.status(for: tapShortcut(), hasConflict: true)
        #expect(conflict == .tapConflict)
        #expect(conflict.badgeText == ShortcutStatus.conflict.badgeText)
        #expect(conflict.tone == .caution)
        #expect(conflict.message?.contains("double tap") == true)
        var backToKeys = tapShortcut()
        backToKeys.trigger = ShortcutTriggerStyle.keys.applied(to: backToKeys.trigger)
        #expect(ShortcutPresentation.status(for: backToKeys, hasConflict: false) == .incomplete)
        #expect(ShortcutPresentation.shortcutText(for: backToKeys) == nil)
    }

    @Test("The model publishes a tap rule, and drops a repeat the edited shortcut can't have")
    func modelEdits() async throws {
        let runtime = MockRuntimeController()
        let model = await makeRenderModel(runtime: runtime)
        model.addKeyboardMapping()
        let id = try #require(model.selectedMappingID)
        model.updateMapping(id: id) {
            $0.isEnabled = true
            $0.trigger = TriggerDefinition(kind: .keyboard, keyCode: 38, modifiers: [.control])
            $0.action = .init(kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 125, modifiers: []))
            $0.repeatsWhileHeld = true
        }
        #expect(model.mappings.first?.repeatsWhileHeld == true)
        #expect(runtime.snapshots.last?.needsModifierEvents == false)
        model.updateMapping(id: id) { $0.trigger = ShortcutTriggerStyle.doubleTap.applied(to: $0.trigger) }
        #expect(model.mappings.first?.repeatsWhileHeld == nil)
        #expect(runtime.snapshots.last?.needsModifierEvents == true)
        #expect(runtime.snapshots.last?.keyboardMappings.map(\.id) == [id])
        model.updateMapping(id: id) { $0.trigger = ShortcutTriggerStyle.keys.applied(to: $0.trigger) }
        #expect(runtime.snapshots.last?.keyboardMappings.isEmpty == true)
        model.addKeyboardMapping()
        model.deleteMapping(id: try #require(model.selectedMappingID))
        #expect(model.selectedMappingID == id)
    }
}

/// Render checks run in the serial render pass (see Scripts/test.sh).
@MainActor
@Suite("Modifier-tap shortcut rendering", .serialized)
struct ModifierTapRenderTests {
    @Test("The editor renders for keys, taps, a conflict, and a repeating shortcut in every variant")
    func renders() async throws {
        let model = await makeRenderModel()
        let pressKeys = ActionDefinition(
            kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 125, modifiers: []))
        let triggers: [TriggerDefinition] = [
            TriggerDefinition(kind: .keyboard, keyCode: 38, modifiers: [.control]), .modifierTap(.rightCommand),
            .modifierTap(.rightCommand, count: 2), .modifierTap(.leftShift),
        ]
        var ids: [UUID] = []
        for trigger in triggers {
            model.addKeyboardMapping()
            let id = try #require(model.selectedMappingID)
            ids.append(id)
            model.updateMapping(id: id) {
                $0.isEnabled = true
                $0.trigger = trigger
                $0.action = pressKeys
                $0.repeatsWhileHeld = true
            }
        }
        #expect(model.mappings.map(\.repeatsWhileHeld) == [true, nil, nil, nil])
        #expect(model.conflictingMappingIDs == Set(ids[1...2]))
        for id in ids {
            let page = MappingsView(initiallyExpandedMappingID: id).environmentObject(model)
            for variant in renderVariants {
                #expect(renderedFittingSize(of: page, size: variant.size, appearance: variant.appearance).height > 0)
            }
        }
    }
}
