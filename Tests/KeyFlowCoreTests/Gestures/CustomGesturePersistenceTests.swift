import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Custom gesture persistence and compilation")
struct CustomGesturePersistenceTests {
    @Test("Schema twenty-one migrates to an empty behavior-identical custom collection")
    func schemaTwentyOneMigration() throws {
        let migrated = try ConfigurationMigrator.decode(
            Data(
                """
                {
                  "schemaVersion": 21,
                  "revision": 41,
                  "mappings": [],
                  "gestureSettings": {}
                }
                """.utf8
            ),
            using: JSONDecoder()
        )
        let baseline = RuntimeSnapshot(configuration: .init(revision: 41))
        let migratedSnapshot = RuntimeSnapshot(configuration: migrated)

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.gestureSettings.customGestures.isEmpty)
        #expect(migratedSnapshot.compiledCustomGestures.compiledCount == 0)
        #expect(migratedSnapshot.keyboardMappings == baseline.keyboardMappings)
        #expect(migratedSnapshot.gestureMappings == baseline.gestureMappings)
    }

    @Test("Schema twenty-two preserves legacy safety-tested qualifications")
    func schemaTwentyTwoQualificationMigration() throws {
        var definition = qualifiedDefinition()
        definition.qualification = CustomGestureQualification(
            state: .qualified,
            testedSampleCount: 6,
            verificationLevel: .safetyTested,
            qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var root = try #require(
            JSONSerialization.jsonObject(
                with: encoder.encode(
                    KeyFlowConfiguration(schemaVersion: 22, gestureSettings: settings)
                )
            ) as? [String: Any]
        )
        var gestureSettings = try #require(root["gestureSettings"] as? [String: Any])
        var definitions = try #require(gestureSettings["customGestures"] as? [[String: Any]])
        var qualification = try #require(definitions[0]["qualification"] as? [String: Any])
        qualification.removeValue(forKey: "verificationLevel")
        definitions[0]["qualification"] = qualification
        gestureSettings["customGestures"] = definitions
        root["gestureSettings"] = gestureSettings
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let migrated = try ConfigurationMigrator.decode(
            JSONSerialization.data(withJSONObject: root),
            using: decoder
        )

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(
            migrated.gestureSettings.customGestures.first?.qualification.verificationLevel
                == .safetyTested
        )
    }

    @Test("Schema twenty-three preserves learned shape thresholds through migration")
    func schemaTwentyThreeShapeThresholdMigration() throws {
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [shapePath(), shapePath(), shapePath()],
            isScaleInvariant: true,
            isRotationInvariant: true,
            requiredSimilarity: 0.72
        )
        var definition = qualifiedDefinition()
        definition.stages = [CustomGestureStage(primitive: .shape(template))]
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        let data = try JSONEncoder().encode(
            KeyFlowConfiguration(schemaVersion: 23, gestureSettings: settings)
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())
        let migratedPrimitive = try #require(
            migrated.gestureSettings.customGestures.first?.stages.first?.primitive
        )
        guard case let .shape(migratedTemplate) = migratedPrimitive else {
            Issue.record("Expected the migrated gesture to retain its shape template")
            return
        }

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migratedTemplate == template)
        #expect(abs(migratedTemplate.requiredSimilarity - 0.72) < 0.000_001)
    }

    @Test("A qualified definition round-trips and compiles immutable execution metadata")
    func definitionRoundTrip() throws {
        let definition = qualifiedDefinition()
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        let configuration = KeyFlowConfiguration(revision: 12, gestureSettings: settings)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(configuration)
        let decoded = try ConfigurationMigrator.decode(data, using: decoder)
        let runtime = RuntimeSnapshot(configuration: decoded)

        #expect(decoded.gestureSettings.customGestures == [definition])
        #expect(
            decoded.gestureSettings.customGestures[0].qualification.verificationLevel
                == .safetyTested
        )
        #expect(runtime.compiledCustomGestures.snapshot.generation == 12)
        #expect(runtime.compiledCustomGestures.snapshot.gestures.map(\.id) == [definition.id])
        #expect(
            runtime.compiledCustomGestures.metadataByGestureID[definition.id]?.definitionRevision
                == definition.revision
        )
    }

    @Test("Positive-only verification level round-trips explicitly")
    func positiveOnlyQualificationRoundTrip() throws {
        let original = CustomGestureQualification(
            state: .qualified,
            testedSampleCount: 3,
            verificationLevel: .positiveExamplesOnly,
            qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(
            CustomGestureQualification.self,
            from: encoder.encode(original)
        )

        #expect(decoded == original)
        #expect(decoded.verificationLevel == .positiveExamplesOnly)
    }

    @Test("Unknown content is retained for recovery but disabled while healthy siblings survive")
    func unknownContentFailsClosed() throws {
        let first = qualifiedDefinition(name: "Future Primitive")
        let second = qualifiedDefinition(name: "Healthy")
        var settings = GestureSettings.default
        settings.customGestures = [first, second]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var root = try #require(
            JSONSerialization.jsonObject(
                with: encoder.encode(KeyFlowConfiguration(gestureSettings: settings))
            ) as? [String: Any]
        )
        var gestureSettings = try #require(root["gestureSettings"] as? [String: Any])
        var definitions = try #require(gestureSettings["customGestures"] as? [[String: Any]])
        var stages = try #require(definitions[0]["stages"] as? [[String: Any]])
        var primitive = try #require(stages[0]["primitive"] as? [String: Any])
        primitive["kind"] = "futureForceSpiral"
        stages[0]["primitive"] = primitive
        definitions[0]["stages"] = stages
        definitions.append(["malformed": true])
        gestureSettings["customGestures"] = definitions
        root["gestureSettings"] = gestureSettings
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try ConfigurationMigrator.decode(
            JSONSerialization.data(withJSONObject: root),
            using: decoder
        )
        let future = try #require(decoded.gestureSettings.customGestures.first { $0.id == first.id })
        let runtime = RuntimeSnapshot(configuration: decoded)

        #expect(decoded.gestureSettings.customGestures.count == 2)
        #expect(!future.isEnabled)
        #expect(future.qualification.state == .unsupported)
        #expect(runtime.compiledCustomGestures.snapshot.gestures.map(\.id) == [second.id])
    }

    @Test("Invalid and unqualified definitions never partially compile")
    func invalidDefinitionsFailClosed() {
        var invalid = qualifiedDefinition(name: "Invalid")
        invalid.stages[0].maximumDuration = -.infinity
        var draft = qualifiedDefinition(name: "Draft")
        draft.qualification = .draft
        let valid = qualifiedDefinition(name: "Valid")

        let result = CustomGestureCompiler.compile([invalid, draft, valid], generation: 7)

        #expect(result.snapshot.gestures.map(\.id) == [valid.id])
        if case let .invalid(issues)? = result.rejections[invalid.id] {
            #expect(issues.contains(.invalidStageDuration(index: 0)))
        } else {
            Issue.record("Expected typed invalid-stage rejection")
        }
        #expect(result.rejections[draft.id] == .notQualified)
        #expect(result.metadataByGestureID[invalid.id] == nil)
    }

    @Test("Collection and identity limits fail closed without traps")
    func collectionLimits() {
        let tooMany = (0...CompiledGestureSnapshot.maximumGestureCount).map {
            qualifiedDefinition(name: "Gesture \($0)")
        }
        let overLimit = CustomGestureCompiler.compile(tooMany, generation: 1)
        let duplicate = qualifiedDefinition(name: "Duplicate")
        var sameIdentity = qualifiedDefinition(name: "Same identity")
        sameIdentity.id = duplicate.id
        let duplicates = CustomGestureCompiler.compile([duplicate, sameIdentity], generation: 2)

        #expect(overLimit.compiledCount == 0)
        #expect(overLimit.rejections.count == tooMany.count)
        #expect(duplicates.compiledCount == 0)
        #expect(duplicates.rejections[duplicate.id] == .duplicateIdentifier)
    }

    @Test("Unsupported action kinds cannot become executable")
    func unknownActionFailsClosed() throws {
        let definition = qualifiedDefinition()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var object = try #require(
            JSONSerialization.jsonObject(with: encoder.encode(definition)) as? [String: Any]
        )
        var action = try #require(object["action"] as? [String: Any])
        action["kind"] = "futureDangerousAction"
        object["action"] = action
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(
            CustomGestureDefinition.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        let result = CustomGestureCompiler.compile([decoded], generation: 3)

        #expect(!decoded.isEnabled)
        #expect(decoded.qualification.state == .unsupported)
        #expect(result.compiledCount == 0)
    }

    @Test("Early reservation is explicit, exact, zone-bound, and compilable only when safe")
    func earlyReservationValidationAndCompilation() {
        var definition = qualifiedDefinition(name: "Reserved Right")
        definition.coexistence = .earlyReservation

        #expect(CustomGestureValidator.validate(definition).isEmpty)
        let compiled = CustomGestureCompiler.compile([definition], generation: 4)
        #expect(compiled.snapshot.gestures.map(\.id) == [definition.id])
        #expect(compiled.metadataByGestureID[definition.id]?.coexistence == .earlyReservation)

        definition.fingerRange.maximum = 5
        definition.stages[0].initialZone = nil
        let issues = CustomGestureValidator.validate(definition)
        #expect(issues.contains(.earlyReservationRequiresExactFingerCount))
        #expect(issues.contains(.earlyReservationRequiresInitialZone))
        #expect(CustomGestureCompiler.compile([definition], generation: 5).compiledCount == 0)
    }

    @Test("Continuous activation compiles only for compatible translation shapes and actions")
    func continuousActivationCompilation() {
        var oneAxis = qualifiedDefinition(name: "Continuous Right")
        oneAxis.activation = .continuousOneAxis
        oneAxis.action = .supported(ActionDefinition(kind: .volumeUp, value: ""))
        var twoAxis = qualifiedDefinition(name: "Free Window Control")
        twoAxis.activation = .continuousTwoAxis
        twoAxis.stages[0].primitive = .translation(
            direction: .any,
            activationDistance: 0.04,
            minimumDirectionalAlignment: 0.55
        )
        twoAxis.action = .supported(ActionDefinition(kind: .windowSwitcher, value: ""))

        let result = CustomGestureCompiler.compile([oneAxis, twoAxis], generation: 6)

        #expect(Set(result.snapshot.gestures.map(\.id)) == Set([oneAxis.id, twoAxis.id]))
        #expect(result.metadataByGestureID[oneAxis.id]?.translationDirection == .right)
        #expect(result.metadataByGestureID[twoAxis.id]?.translationDirection == .any)

        var invalid = oneAxis
        invalid.stages[0].primitive = .tap(maximumMovement: 0.03)
        #expect(
            CustomGestureValidator.validate(invalid).contains(
                .activationDoesNotMatchStages
            )
        )
        #expect(CustomGestureCompiler.compile([invalid], generation: 7).compiledCount == 0)
    }

    @Test("One and two-finger discrete gestures compile while unsafe continuous ownership fails closed")
    func lowContactCompilationPolicy() {
        for fingerCount in 1...2 {
            var definition = qualifiedDefinition(name: "\(fingerCount)-Finger Right")
            definition.fingerRange = .init(minimum: fingerCount, maximum: fingerCount)
            definition.coexistence = .lateSuppression

            #expect(CustomGestureValidator.validate(definition).isEmpty)
            #expect(
                CustomGestureCompiler.compile([definition], generation: UInt64(fingerCount))
                    .snapshot.gestures.map(\.id) == [definition.id]
            )

            definition.activation = .continuousOneAxis
            definition.action = .supported(ActionDefinition(kind: .volumeUp, value: ""))
            #expect(CustomGestureValidator.validate(definition).contains(.unsupportedFingerRange))

            definition.activation = .discrete
            definition.action = .supported(ActionDefinition(kind: .toggleMute, value: ""))
            definition.coexistence = .earlyReservation
            #expect(CustomGestureValidator.validate(definition).contains(.unsupportedFingerRange))
        }
    }

    @Test("Repository backup recovery and stale-write protection include custom definitions")
    func repositoryRecovery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = directory.appendingPathComponent("configuration.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        var settings = GestureSettings.default
        let definition = qualifiedDefinition()
        settings.customGestures = [definition]
        let repository = ConfigurationRepository(fileURL: fileURL)

        try await repository.save(.init(revision: 1, gestureSettings: settings))
        try await repository.save(.init(revision: 2))
        try await repository.save(.init(revision: 1, gestureSettings: settings))
        let current = try await ConfigurationRepository(fileURL: fileURL).load()
        #expect(current.revision == 2)
        #expect(current.gestureSettings.customGestures.isEmpty)

        try Data("corrupt".utf8).write(to: fileURL, options: .atomic)
        let recovered = try await ConfigurationRepository(fileURL: fileURL).load()

        #expect(recovered.revision == 1)
        #expect(recovered.gestureSettings.customGestures.map(\.id) == [definition.id])
    }

    private func qualifiedDefinition(
        name: String = "Four-Finger Right"
    ) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: name,
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.06,
                        minimumDirectionalAlignment: 0.88
                    ),
                    initialZone: .center,
                    maximumDuration: 1.5
                )
            ],
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            revision: 3
        )
    }

    private func shapePath() -> [NormalizedPoint] {
        [
            NormalizedPoint(x: 0.25, y: 0.25),
            NormalizedPoint(x: 0.4, y: 0.25),
            NormalizedPoint(x: 0.55, y: 0.25),
            NormalizedPoint(x: 0.7, y: 0.25),
            NormalizedPoint(x: 0.7, y: 0.4),
            NormalizedPoint(x: 0.7, y: 0.55),
            NormalizedPoint(x: 0.7, y: 0.7),
        ]
    }
}
