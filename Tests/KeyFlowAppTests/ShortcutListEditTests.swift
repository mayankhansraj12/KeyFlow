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

    @Test("A move saves the new order in one revision and leaves every mapping as it was")
    func move() async throws {
        let (model, store) = await model("A g1 B g2 C")
        let before = model.mappings
        let selected = model.selectedMappingID

        let moved = model.moveMapping(
            id: try id("C", in: model), .toTop, among: ShortcutListFixture.listedIDs(model.mappings))
        await model.flushPendingConfigurationSave()

        #expect(moved)
        #expect(ShortcutListFixture.names(model.mappings) == "C A g1 B g2")
        #expect(Set(model.mappings) == Set(before))
        #expect(model.selectedMappingID == selected)
        #expect(model.revision == 8)
        #expect(await store.saves.map(\.revision) == [8])
        #expect(await store.saves.last?.mappings == model.mappings)
    }

    @Test("A move that changes nothing creates no revision and saves nothing")
    func noOperationMove() async throws {
        let (model, store) = await model("A g1 B")
        let listedIDs = ShortcutListFixture.listedIDs(model.mappings)
        let first = try id("A", in: model)
        let second = try id("B", in: model)

        #expect(!model.moveMapping(id: first, .up, among: listedIDs))
        #expect(!model.moveMapping(id: first, .before(second), among: listedIDs))
        #expect(!model.moveMapping(id: second, .toBottom, among: listedIDs))
        await model.flushPendingConfigurationSave()

        #expect(ShortcutListFixture.names(model.mappings) == "A g1 B")
        #expect(model.revision == 7)
        #expect(await store.saves.isEmpty)
    }

    @Test("Between two shortcuts with the same keys and apps, the first in the list runs")
    func precedence() async throws {
        let (model, _) = await model("A B")
        func running() throws -> String {
            let index = KeyboardTriggerIndex(mappings: model.mappings)
            let position = try #require(index.ruleIndex(keyCode: 40, modifiers: [.command, .option]))
            return model.mappings[Int(position)].name
        }
        #expect(try running() == "A")
        model.moveMapping(id: try id("B", in: model), .up, among: ShortcutListFixture.listedIDs(model.mappings))
        #expect(try running() == "B")
    }

    @Test("While the configuration is read-only, duplicating and moving are refused and undone")
    func readOnly() async throws {
        let (model, store) = await model("A g1 B")
        await store.setSaveError(ConfigurationStoreError.changedByAnotherProcess(storedRevision: 90))
        model.setMenuBarIconStyle(.pointer)
        await model.flushPendingConfigurationSave()
        #expect(model.configurationStatus == .readOnly(.changedByAnotherProcess))
        await store.setSaveError(nil)
        let before = model.mappings
        let revision = model.revision
        let selected = model.selectedMappingID
        let saves = await store.saves.count

        model.duplicateMapping(id: try id("B", in: model))
        #expect(model.mappings == before)
        #expect(model.errorMessage == ConfigurationPersistenceError.readOnly.errorDescription)

        model.errorMessage = nil
        let moved = model.moveMapping(
            id: try id("B", in: model), .toTop, among: ShortcutListFixture.listedIDs(model.mappings))
        await model.flushPendingConfigurationSave()

        #expect(!moved)
        #expect(model.mappings == before)
        #expect(model.errorMessage == ConfigurationPersistenceError.readOnly.errorDescription)
        #expect(model.selectedMappingID == selected)
        #expect(model.revision == revision)
        #expect(await store.saves.count == saves)
    }
}
