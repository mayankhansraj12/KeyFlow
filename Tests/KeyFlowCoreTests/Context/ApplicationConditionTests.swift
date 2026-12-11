import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Per-app rules")
struct ApplicationConditionTests {
    private func rule(
        _ name: String, keyCode: UInt16 = 40, _ condition: ApplicationCondition? = nil, enabled: Bool = true
    ) -> Mapping {
        Mapping(
            name: name,
            isEnabled: enabled,
            trigger: .init(kind: .keyboard, keyCode: keyCode, modifiers: [.command, .option]),
            action: .init(kind: .launchApplication, value: "com.apple.\(name)"),
            applicationCondition: condition
        )
    }

    private let terminal = ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.apple.Terminal"])
    private let notTerminal = ApplicationCondition(mode: .exceptIn, bundleIdentifiers: ["COM.APPLE.TERMINAL"])

    @Test("Conditions match bundle identifiers without regard to case")
    func applies() {
        #expect(terminal.applies(to: "com.apple.terminal"))
        #expect(!terminal.applies(to: "com.apple.Safari"))
        #expect(!terminal.applies(to: nil))
        #expect(notTerminal.applies(to: "com.apple.Safari"))
        #expect(!notTerminal.applies(to: "com.apple.Terminal"))
        #expect(notTerminal.applies(to: nil))
    }

    @Test("Same keys conflict only when the apps they apply in overlap")
    func domains() {
        let other = ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.apple.Safari"])
        let both = ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.apple.safari", "com.apple.Mail"])
        #expect(ApplicationCondition.domainsOverlap(nil, nil))
        #expect(ApplicationCondition.domainsOverlap(nil, notTerminal))
        #expect(ApplicationCondition.domainsOverlap(notTerminal, notTerminal))
        #expect(!ApplicationCondition.domainsOverlap(terminal, nil))
        #expect(!ApplicationCondition.domainsOverlap(terminal, notTerminal))
        #expect(!ApplicationCondition.domainsOverlap(terminal, other))
        #expect(ApplicationCondition.domainsOverlap(other, both))

        let global = rule("Global")
        let override = rule("Override", terminal)
        let duplicate = rule("Duplicate")
        let conflicts = MappingCollectionValidator.conflictingMappingIDs(in: [global, override, duplicate])
        #expect(conflicts == [global.id, duplicate.id])
    }

    @Test("An only-in rule wins in its app, then everywhere-except, then a plain rule")
    func precedence() {
        let global = rule("Global")
        let except = rule("Except", notTerminal)
        let only = rule("Only", terminal)
        let mappings = [global, except, only]
        let table = ApplicationContextTable(conditions: mappings.map(\.applicationCondition), suspendedApplications: [])
        let index = KeyboardTriggerIndex(mappings: mappings, applications: table)
        let terminalIndex = table.index(of: "com.apple.Terminal")
        #expect(terminalIndex != ApplicationContextTable.unknown)
        #expect(index.ruleIndex(keyCode: 40, modifiers: [.command, .option], application: terminalIndex) == 2)
        #expect(index.ruleIndex(keyCode: 40, modifiers: [.command, .option], application: -1) == 1)
        let onlyGlobal = KeyboardTriggerIndex(mappings: [only, global])
        #expect(onlyGlobal.ruleIndex(keyCode: 40, modifiers: [.command, .option]) == 1)
        let onlyOnly = KeyboardTriggerIndex(mappings: [only])
        #expect(onlyOnly.ruleIndex(keyCode: 40, modifiers: [.command, .option]) == nil)
    }

    @Test("The context table indexes apps once and marks suspended ones")
    func table() {
        let table = ApplicationContextTable(
            conditions: [terminal, notTerminal, nil], suspendedApplications: ["com.example.Game", "com.apple.terminal"])
        #expect(table.index(of: "com.apple.Terminal") == table.index(of: "COM.apple.terminal"))
        #expect(table.isSuspended(table.index(of: "com.example.game")))
        #expect(table.isSuspended(table.index(of: "com.apple.Terminal")))
        #expect(!table.isSuspended(table.index(of: "com.apple.Safari")))
        #expect(!table.isSuspended(ApplicationContextTable.unknown))
        #expect(table.index(of: nil) == ApplicationContextTable.unknown)
    }

    @Test("A runtime snapshot honours conditions, and the engine passes the app through")
    func snapshotAndEngine() {
        var preferences = ApplicationPreferences.default
        preferences.suspendedApplications = ["com.example.Game"]
        let configuration = KeyFlowConfiguration(
            mappings: [rule("Global"), rule("Only", terminal)], applicationPreferences: preferences)
        let snapshot = RuntimeSnapshot(configuration: configuration)
        #expect(snapshot.keyboardMappings.count == 2)
        let terminalIndex = snapshot.applications.index(of: "com.apple.Terminal")
        var engine = KeyboardTriggerEngine()
        let decision = engine.handle(
            KeyInputEvent(phase: .down, keyCode: 40, modifiers: [.command, .option], timestamp: 0),
            index: snapshot.keyboardIndex, mappings: snapshot.keyboardMappings, isPaused: false,
            application: terminalIndex)
        #expect(decision.firedRuleIndex == 1)
        #expect(snapshot.applications.isSuspended(snapshot.applications.index(of: "com.example.Game")))
    }

    @Test("Conditions need one to 32 apps, round-trip, and older files decode without them")
    func validationAndCoding() throws {
        #expect(
            MappingValidator.validate(rule("Empty", ApplicationCondition(mode: .onlyIn, bundleIdentifiers: [" "])))
                .contains(.missingConditionApplications))
        let many = (0..<33).map { "com.example.app\($0)" }
        #expect(
            MappingValidator.validate(rule("Many", ApplicationCondition(mode: .exceptIn, bundleIdentifiers: many)))
                .contains(.tooManyConditionApplications))
        #expect(MappingValidator.validate(rule("Fine", terminal)).isEmpty)
        let original = rule("Coded", terminal)
        let decoded = try JSONDecoder().decode(Mapping.self, from: JSONEncoder().encode(original))
        #expect(decoded.applicationCondition == terminal)
        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rule("Plain"))) as? [String: Any]
        #expect(plain?["applicationCondition"] == nil)
        let preferences = try JSONDecoder().decode(
            ApplicationPreferences.self, from: Data(#"{"suspendedApplications":["a","b"]}"#.utf8))
        #expect(preferences.suspendedApplications == ["a", "b"])
        #expect(MappingValidationError.missingConditionApplications.errorDescription?.isEmpty == false)
    }

    @Test("A schema 25 file migrates to the current schema unchanged")
    func migration() throws {
        let data = Data(#"{"schemaVersion":25,"revision":2,"mappings":[]}"#.utf8)
        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())
        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.applicationPreferences.suspendedApplications.isEmpty)
        #expect(migrated.applicationPreferences.windowManagement == .default)
    }
}
