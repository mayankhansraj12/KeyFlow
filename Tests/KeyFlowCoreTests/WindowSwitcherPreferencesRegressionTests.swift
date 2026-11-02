import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Window switcher preferences regressions")
struct WindowSwitcherPreferencesRegressionTests {
    @Test("Schema 10 without a navigation speed migrates to the 1x default, not 2.5x")
    func schemaTenMissingSpeedMigratesToDefault() throws {
        let configuration = try decode(schema: 10, switcher: #"{"cardSize":"large"}"#)

        #expect(configuration.windowSwitcherPreferences.navigationSpeed == 1)
        #expect(configuration.windowSwitcherPreferences.cardSize == .large)
    }

    @Test("Schema 9 with an unknown named speed migrates to the 1x default")
    func schemaNineUnknownSpeedMigratesToDefault() throws {
        let configuration = try decode(schema: 9, switcher: #"{"navigationSpeed":"turbo"}"#)

        #expect(configuration.windowSwitcherPreferences.navigationSpeed == 1)
    }

    @Test("Schema 9 and 10 files without switcher preferences migrate to the 1x default")
    func legacyFilesWithoutSwitcherPreferencesMigrateToDefault() throws {
        for schema in [9, 10] {
            let configuration = try decode(schema: schema, switcher: nil)
            #expect(configuration.windowSwitcherPreferences.navigationSpeed == 1)
        }
    }

    @Test("Stored legacy speeds keep their migrated anchors")
    func storedLegacySpeedsKeepAnchors() throws {
        let controlled = try decode(schema: 9, switcher: #"{"navigationSpeed":"controlled"}"#)
        let fast = try decode(schema: 9, switcher: #"{"navigationSpeed":"fast"}"#)
        let slowest = try decode(schema: 10, switcher: #"{"navigationSpeed":0}"#)
        let midpoint = try decode(schema: 10, switcher: #"{"navigationSpeed":0.5}"#)

        #expect(controlled.windowSwitcherPreferences.navigationSpeed == 0.25)
        #expect(fast.windowSwitcherPreferences.navigationSpeed == 2.5)
        #expect(slowest.windowSwitcherPreferences.navigationSpeed == 0.25)
        #expect(midpoint.windowSwitcherPreferences.navigationSpeed == 1)
    }

    @Test("Current-schema files decode missing or named speeds on the multiplier scale")
    func currentSchemaUsesMultiplierScale() throws {
        let current = KeyFlowConfiguration.currentSchemaVersion
        let missing = try decode(schema: current, switcher: #"{"cardSize":"compact"}"#)
        let named = try decode(schema: current, switcher: #"{"navigationSpeed":"fast"}"#)
        let stored = try decode(schema: current, switcher: #"{"navigationSpeed":1.75}"#)

        #expect(missing.windowSwitcherPreferences.navigationSpeed == 1)
        #expect(named.windowSwitcherPreferences.navigationSpeed == 2.5)
        #expect(stored.windowSwitcherPreferences.navigationSpeed == 1.75)
    }

    @Test("The schema default speed follows the scale each schema stores")
    func schemaDefaultSpeed() {
        #expect(WindowSwitcherPreferences.defaultNavigationSpeed(forSchema: 9) == 0.5)
        #expect(WindowSwitcherPreferences.defaultNavigationSpeed(forSchema: 10) == 0.5)
        #expect(WindowSwitcherPreferences.defaultNavigationSpeed(forSchema: 11) == 1)
        #expect(
            WindowSwitcherPreferences.defaultNavigationSpeed(forSchema: KeyFlowConfiguration.currentSchemaVersion)
                == WindowSwitcherPreferences.default.navigationSpeed
        )
    }

    private func decode(schema: Int, switcher: String?) throws -> KeyFlowConfiguration {
        let switcherField = switcher.map { #","windowSwitcherPreferences":"# + $0 } ?? ""
        let json = #"{"schemaVersion":\#(schema),"revision":3,"mappings":[]\#(switcherField)}"#
        return try ConfigurationMigrator.decode(Data(json.utf8), using: JSONDecoder())
    }
}
