import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Gesture calibration profiles")
struct GestureCalibrationProfileTests {
    @Test("A validated profile round-trips without storing raw touch data")
    func profileRoundTrip() throws {
        let profile = try profileFixture()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(profile)
        let decoded = try decoder.decode(GestureCalibrationProfile.self, from: data)
        let json = try #require(String(data: data, encoding: .utf8))

        #expect(decoded == profile)
        #expect(!json.contains("frames"))
        #expect(!json.contains("centroid"))
        #expect(!json.contains("coordinates"))
    }

    @Test("Schema twenty migrates to exact production gesture defaults")
    func schemaTwentyMigration() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let configuration = try ConfigurationMigrator.decode(
            Data(
                """
                {
                  "schemaVersion": 20,
                  "revision": 9,
                  "mappings": []
                }
                """.utf8
            ),
            using: decoder
        )

        #expect(configuration.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(configuration.gestureSettings.calibrationProfile == nil)
        #expect(RuntimeSnapshot(configuration: configuration).gestureRecognitionThresholds == .productionDefault)
    }

    @Test("An unsupported nested profile fails closed without rejecting the configuration")
    func unsupportedProfileFailsClosed() throws {
        var settings = GestureSettings.default
        settings.calibrationProfile = try profileFixture()
        let configuration = KeyFlowConfiguration(gestureSettings: settings)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(configuration)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var gestureSettings = try #require(object["gestureSettings"] as? [String: Any])
        var profile = try #require(gestureSettings["calibrationProfile"] as? [String: Any])
        profile["profileVersion"] = 999
        gestureSettings["calibrationProfile"] = profile
        object["gestureSettings"] = gestureSettings
        let invalidData = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try ConfigurationMigrator.decode(invalidData, using: decoder)

        #expect(decoded.gestureSettings.calibrationProfile == nil)
        #expect(RuntimeSnapshot(configuration: decoded).gestureRecognitionThresholds == .productionDefault)
    }

    @Test("Runtime snapshots activate only the stored immutable thresholds")
    func runtimeThresholdSelection() throws {
        var settings = GestureSettings.default
        let profile = try profileFixture()
        settings.calibrationProfile = profile

        let calibrated = RuntimeSnapshot(configuration: .init(gestureSettings: settings))
        let defaults = RuntimeSnapshot(configuration: .init())

        #expect(calibrated.gestureRecognitionThresholds == profile.thresholds)
        #expect(defaults.gestureRecognitionThresholds == .productionDefault)
    }

    private func profileFixture() throws -> GestureCalibrationProfile {
        try GestureCalibrationProfile(
            thresholds: GestureRecognitionThresholds(
                horizontalActivationDistance: 0.012,
                verticalActivationDistance: 0.009,
                axisDominanceRatio: 1.4
            ),
            quality: .good,
            calibratedAt: Date(timeIntervalSince1970: 1_700_000_000),
            operatingSystemMajorVersion: 15,
            operatingSystemBuild: "Version 15.5 (Build 24F74)",
            acceptedTrialCount: 18,
            completedTrialKinds: GestureCalibrationTrialKind.allCases
        )
    }
}
