import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

/// A, B, and C are keyboard shortcuts the list shows; g1 and g2 are trackpad
/// mappings from older configurations that it hides.
enum ShortcutListFixture {
    static func mapping(_ name: String) -> Mapping {
        let isHidden = name.hasPrefix("g")
        return Mapping(
            name: name,
            isEnabled: true,
            trigger: isHidden
                ? TriggerDefinition(kind: .threeFingerTap)
                : TriggerDefinition(kind: .keyboard, keyCode: 40, modifiers: [.command, .option]),
            action: ActionDefinition(kind: .playPause, value: ""),
            createdAt: Date(timeIntervalSince1970: 1_000),
            updatedAt: Date(timeIntervalSince1970: 2_000)
        )
    }

    static func mappings(_ names: String) -> [Mapping] {
        names.split(separator: " ").map { mapping(String($0)) }
    }

    static func listedIDs(_ mappings: [Mapping]) -> [UUID] {
        mappings.filter { $0.trigger.kind == .keyboard }.map(\.id)
    }

    static func names(_ mappings: [Mapping]) -> String {
        mappings.map(\.name).joined(separator: " ")
    }
}

@MainActor
@Suite("Shortcut list edits", .serialized)
struct ShortcutListEditTests {
    private func model(_ names: String) async -> (model: AppModel, store: ScriptedConfigurationStore) {
        let store = ScriptedConfigurationStore(
            configuration: KeyFlowConfiguration(revision: 7, mappings: ShortcutListFixture.mappings(names)))
        let model = makePersistenceModel(store: store)
        await model.startIfNeeded()
        return (model, store)
    }

    private func id(_ name: String, in model: AppModel) throws -> UUID {
        try #require(model.mappings.first { $0.name == name }?.id)
    }

    @Test("A duplicate follows its original, is new and turned off, and becomes selected")
    func duplicate() async throws {
        let (model, store) = await model("A B g1 C")
        let original = try id("B", in: model)
        model.updateMapping(id: original) {
            $0.action = ActionDefinition(
                kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 9, modifiers: [.command]))
            $0.applicationCondition = ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.apple.finder"])
            $0.consumesKeyboardInput = false
        }
        let source = try #require(model.mappings.first { $0.id == original })
        let revision = model.revision
        let started = Date.now

        model.duplicateMapping(id: original)
        await model.flushPendingConfigurationSave()

        #expect(ShortcutListFixture.names(model.mappings) == "A B B g1 C")
        let copy = model.mappings[2]
        #expect(model.mappings[1] == source)
        #expect(copy.id != source.id)
        #expect(!copy.isEnabled)
        #expect(copy.createdAt >= started)
        #expect(copy.updatedAt == copy.createdAt)
        #expect(copy.trigger == source.trigger)
        #expect(copy.action == source.action)
        #expect(copy.applicationCondition == source.applicationCondition)
        #expect(copy.consumesKeyboardInput == source.consumesKeyboardInput)
        #expect(model.selectedMappingID == copy.id)
        #expect(!model.conflictingMappingIDs.contains(copy.id))
        #expect(model.revision == revision + 1)
        #expect(await store.saves.last?.mappings == model.mappings)
    }

    @Test("Duplicating a mapping that no longer exists changes nothing")
    func duplicateMissing() async {
        let (model, _) = await model("A B")
        let before = model.mappings
        model.duplicateMapping(id: UUID())
        #expect(model.mappings == before)
        #expect(model.revision == 7)
    }

    @Test("While the configuration is read-only, duplicating is refused and undone")
    func readOnlyDuplicate() async throws {
        let (model, store) = await model("A g1 B")
        await store.setSaveError(ConfigurationStoreError.changedByAnotherProcess(storedRevision: 90))
        model.setMenuBarIconStyle(.pointer)
        await model.flushPendingConfigurationSave()
        await store.setSaveError(nil)
        let before = model.mappings
        let selected = model.selectedMappingID
        model.duplicateMapping(id: try id("B", in: model))
        #expect(model.mappings == before)
        #expect(model.selectedMappingID == selected)
        #expect(model.errorMessage == ConfigurationPersistenceError.readOnly.errorDescription)
    }
}
