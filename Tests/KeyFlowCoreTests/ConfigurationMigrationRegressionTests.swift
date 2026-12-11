import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Configuration migration and lossless decoding")
struct ConfigurationMigrationRegressionTests {
    @Test("A schema without a migration step fails instead of looping forever")
    func missingMigrationStepThrows() throws {
        let current = KeyFlowConfiguration.currentSchemaVersion
        #expect(throws: ConfigurationMigrationError.unsupportedSchema(current)) {
            _ = try ConfigurationMigrator.migrateOneVersion(
                KeyFlowConfiguration(schemaVersion: current),
                storedSchemaVersion: current
            )
        }

        var stepCount = 0
        #expect(throws: ConfigurationMigrationError.unsupportedSchema(current - 1)) {
            _ = try ConfigurationMigrator.migrate(
                KeyFlowConfiguration(schemaVersion: current - 1),
                storedSchemaVersion: current - 1
            ) { configuration, _ in
                stepCount += 1
                return configuration
            }
        }
        #expect(stepCount == 1)
    }

    @Test("Only configurations that already saved screenshot copies keep the copy after Schema 8")
    func screenshotCopyMigrationPreservesIntent() throws {
        let schemaSeven = try decode(storage(schema: 7, mode: "systemDefault"))
        let customFolderSix = try decode(storage(schema: 6, mode: "customFolder"))
        let defaultSix = try decode(storage(schema: 6, mode: "systemDefault"))
        let schemaFive = try decode(#"{"schemaVersion":5,"revision":1,"mappings":[]}"#)

        #expect(schemaSeven.gestureSettings.screenshotStorage.saveAdditionalCopy)
        #expect(customFolderSix.gestureSettings.screenshotStorage.saveAdditionalCopy)
        #expect(!defaultSix.gestureSettings.screenshotStorage.saveAdditionalCopy)
        #expect(!schemaFive.gestureSettings.screenshotStorage.saveAdditionalCopy)
    }

    @Test("Schema three tap and click mappings carry into their fixed-feature equivalents")
    func legacyTapAndClickMappingsMigrate() throws {
        let configuration = try decode(
            """
            {"schemaVersion":3,"revision":2,"mappings":[
              \(legacyMapping(trigger: "fourFingerTap", action: "playPause")),
              \(legacyMapping(trigger: "threeFingerClick", action: "captureScreenshot")),
              \(legacyMapping(trigger: "fiveFingerTap", action: "toggleMute")),
              \(legacyMapping(trigger: "fourFingerTap", action: "captureSelectionScreenshot")),
              \(legacyMapping(trigger: "fourFingerClick", action: "openURL", value: "https://example.com")),
              \(legacyMapping(trigger: "fiveFingerClick", action: "captureSelectionScreenshot", isEnabled: false)),
              \(legacyMapping(trigger: "fiveFingerSwipeUp", action: "volumeUp"))
            ]}
            """
        )
        let settings = configuration.gestureSettings

        #expect(settings.playPause == GestureFeatureSetting(isEnabled: true, trigger: .fourFingerTap))
        #expect(settings.screenshot == GestureFeatureSetting(isEnabled: true, trigger: .threeFingerClick))
        #expect(settings.mute == GestureFeatureSetting(isEnabled: true, trigger: .fiveFingerTap))
        // The second claim on four-finger tap and the disabled mapping stay off.
        #expect(!settings.customScreenshot.isEnabled)
        #expect(settings.volumeAdjustment == GestureFeatureSetting(isEnabled: true, trigger: .fiveFinger))
        #expect(settings.conflictingFeatures.isEmpty)
        #expect(configuration.mappings.count == 7)
    }

    @Test("The dead top-level overlay appearance is decoded but never written")
    func overlayAppearanceIsNotEncoded() throws {
        var configuration = KeyFlowConfiguration(schemaVersion: 13)
        configuration.overlayAppearance.accent = .purple

        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any]

        #expect(object?["overlayAppearance"] == nil)
        #expect(object?["gestureSettings"] != nil)
    }

    @Test("Undecodable custom gestures are kept verbatim and reported as unavailable")
    func undecodableGesturesAreRetained() throws {
        let configuration = try decode(
            """
            {"schemaVersion":24,"revision":3,"mappings":[],"gestureSettings":{"customGestures":[
              {"displayName":"Missing identifier","futureField":{"depth":[1,2.5,true,null]}}
            ]}}
            """
        )

        #expect(configuration.gestureSettings.customGestures.isEmpty)
        #expect(configuration.gestureSettings.unavailableItemCount == 1)
        let stored = try customGestureObjects(in: configuration)
        #expect(stored.count == 1)
        #expect(stored.first?["displayName"] as? String == "Missing identifier")
        let futureField = stored.first?["futureField"] as? [String: Any]
        let depth = futureField?["depth"] as? [Any]
        #expect(depth?.count == 4)
        #expect((depth?[1] as? NSNumber)?.doubleValue == 2.5)
        #expect(depth?[3] is NSNull)
    }

    @Test("Unsupported definitions keep their stored parameters until the user edits them")
    func unsupportedDefinitionsRoundTrip() throws {
        let identifier = UUID()
        let configuration = try decode(
            """
            {"schemaVersion":24,"revision":3,"mappings":[],"gestureSettings":{"customGestures":[
              {"definitionVersion":1,"id":"\(identifier.uuidString)","isEnabled":true,"displayName":"Spiral",
               "fingerRange":{"minimum":3,"maximum":3},"activation":"futureActivation",
               "stages":[{"primitive":{"kind":"futureSpiral","turns":3},"maximumDuration":2}],
               "action":{"kind":"futureAction","value":"payload"},
               "qualification":{"state":"qualified","algorithmVersion":1,"testedSampleCount":6}}
            ]}}
            """
        )
        let definition = try #require(configuration.gestureSettings.customGestures.first)
        #expect(!definition.isEnabled)
        #expect(definition.qualification.state == .unsupported)
        #expect(configuration.gestureSettings.unavailableItemCount == 1)
        #expect(RuntimeSnapshot(configuration: configuration).compiledCustomGestures.compiledCount == 0)

        let stored = try #require(customGestureObjects(in: configuration).first)
        #expect(stored["isEnabled"] as? Bool == true)
        #expect(stored["activation"] as? String == "futureActivation")
        #expect((stored["action"] as? [String: Any])?["value"] as? String == "payload")
        let stage = try #require((stored["stages"] as? [[String: Any]])?.first)
        #expect((stage["primitive"] as? [String: Any])?["turns"] as? Int == 3)

        var edited = configuration
        edited.gestureSettings.customGestures[0].displayName = "Renamed"
        let rewritten = try #require(customGestureObjects(in: edited).first)
        #expect(rewritten["displayName"] as? String == "Renamed")
        #expect(rewritten["isEnabled"] as? Bool == false)
    }

    @Test("An undecodable calibration profile is kept until a new profile replaces it")
    func undecodableCalibrationProfileIsRetained() throws {
        let configuration = try decode(
            """
            {"schemaVersion":24,"revision":3,"mappings":[],"gestureSettings":{
              "calibrationProfile":{"profileVersion":999,"futureThresholds":[0.1,0.2]}}}
            """
        )

        #expect(configuration.gestureSettings.calibrationProfile == nil)
        #expect(configuration.gestureSettings.unavailableItemCount == 1)
        let profile = try storedGestureSettings(of: configuration)["calibrationProfile"] as? [String: Any]
        #expect(profile?["profileVersion"] as? Int == 999)
        #expect((profile?["futureThresholds"] as? [Double]) == [0.1, 0.2])

        let reloaded = try ConfigurationMigrator.decode(
            JSONEncoder().encode(configuration),
            using: JSONDecoder()
        )
        #expect(reloaded.gestureSettings == configuration.gestureSettings)
    }

    @Test("Retained content survives a repository save and reload")
    func retainedContentSurvivesRepositoryRoundTrip() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        try Data(
            """
            {"schemaVersion":24,"revision":3,"mappings":[],"gestureSettings":{"customGestures":[{"bad":1}]}}
            """.utf8
        ).write(to: fixture.fileURL)
        let repository = ConfigurationRepository(fileURL: fixture.fileURL)
        var configuration = try await repository.load()
        configuration.revision = 4
        configuration.gestureSettings.mute.isEnabled = true

        try await repository.save(configuration)

        let reloaded = try await ConfigurationRepository(fileURL: fixture.fileURL).load()
        #expect(reloaded.gestureSettings.mute.isEnabled)
        #expect(reloaded.gestureSettings.unavailableItemCount == 1)
        #expect(try customGestureObjects(in: reloaded).first?["bad"] as? Int == 1)
    }

    private func decode(_ json: String) throws -> KeyFlowConfiguration {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try ConfigurationMigrator.decode(Data(json.utf8), using: decoder)
    }

    private func storedGestureSettings(of configuration: KeyFlowConfiguration) throws -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let object = try JSONSerialization.jsonObject(with: encoder.encode(configuration)) as? [String: Any]
        return try #require(object?["gestureSettings"] as? [String: Any])
    }

    private func customGestureObjects(in configuration: KeyFlowConfiguration) throws -> [[String: Any]] {
        try #require(storedGestureSettings(of: configuration)["customGestures"] as? [[String: Any]])
    }

    private func storage(schema: Int, mode: String) -> String {
        """
        {"schemaVersion":\(schema),"revision":1,"mappings":[],
         "gestureSettings":{"screenshotStorage":{"mode":"\(mode)","customFolderPath":"/tmp"}}}
        """
    }

    private func legacyMapping(
        trigger: String,
        action: String,
        value: String = "",
        isEnabled: Bool = true
    ) -> String {
        """
        {"id":"\(UUID().uuidString)","name":"Legacy","isEnabled":\(isEnabled),
         "trigger":{"kind":"\(trigger)","modifiers":0},"action":{"kind":"\(action)","value":"\(value)"},
         "consumesKeyboardInput":true,"createdAt":"2026-07-14T12:00:00Z","updatedAt":"2026-07-14T12:00:00Z"}
        """
    }
}
