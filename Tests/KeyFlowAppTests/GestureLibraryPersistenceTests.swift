import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@Suite("Gesture Library persistence", .serialized)
@MainActor
struct GestureLibraryPersistenceTests {
    @Test("A validated Library edit saves atomically and republishes one revision")
    func successfulSave() async throws {
        let store = GestureLibraryConfigurationStore(
            configuration: KeyFlowConfiguration(revision: 3)
        )
        let runtime = MockRuntimeController()
        let model = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        await model.startIfNeeded()
        let definition = qualifiedDefinition()

        try await model.persistCustomGestures([definition], expectedRevision: 3)

        #expect(model.revision == 4)
        #expect(model.gestureSettings.customGestures == [definition])
        #expect(await store.savedConfigurations().last?.revision == 4)
        #expect(await store.savedConfigurations().last?.gestureSettings.customGestures == [definition])
        #expect(runtime.snapshots.last?.compiledCustomGestures.compiledCount == 1)
    }

    @Test("Direct editing preserves identity and holds a recognition change until it is retested")
    func directDefinitionEditing() async throws {
        let original = qualifiedDefinition()
        var settings = GestureSettings.default
        settings.customGestures = [original]
        let store = GestureLibraryConfigurationStore(
            configuration: KeyFlowConfiguration(revision: 4, gestureSettings: settings)
        )
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        await appModel.startIfNeeded()
        let library = GestureLibraryModel(appModel: appModel)
        let editor = GestureDefinitionEditorModel(definition: original)

        editor.displayName = "Five-Finger Right"
        editor.updateFingerCount(5)
        let candidate = try editor.preparedDefinition()

        #expect(candidate.id == original.id)
        #expect(candidate.displayName == "Five-Finger Right")
        #expect(candidate.fingerRange == CustomGestureFingerRange(minimum: 5, maximum: 5))
        #expect(candidate.stages[0].maximumDuration == original.stages[0].maximumDuration)
        if case let .translation(direction, distance, alignment) = candidate.stages[0].primitive {
            #expect(direction == .right)
            #expect(distance == 0.06)
            #expect(alignment == 0.88)
        } else {
            Issue.record("Expected the direct editor to preserve the learned translation family")
        }
        #expect(
            library.introducedConflictReport(for: candidate, comparedTo: original)?.outcome
                ?? .qualified < .needsChange
        )

        #expect(candidate.qualification.state == .needsRetest)
        #expect(await library.saveDefinition(candidate))
        let saved = try #require(library.selectedDefinition)
        #expect(library.definitions.count == 1)
        #expect(saved.id == original.id)
        #expect(saved.revision == original.revision + 1)
        #expect(saved.displayName == "Five-Finger Right")
        #expect(saved.qualification.state == .needsRetest)
        #expect(runtime.snapshots.last?.compiledCustomGestures.compiledCount == 0)
        #expect(library.runtimeStatus(for: saved) == .needsRetest)
    }

    @Test("A saved shape keeps an exact per-gesture match threshold")
    func directShapeThresholdEditing() throws {
        let original = try qualifiedShapeDefinition()
        let editor = GestureDefinitionEditorModel(definition: original)

        editor.shapeMatchThresholdPercentage = 72
        editor.chooseShapeFlexibility(.freeTransform)
        let candidate = try editor.preparedDefinition()
        let template = try #require(candidate.stages.first?.primitive.shapeTemplate)

        #expect(candidate.id == original.id)
        #expect(candidate.stages[0].maximumDuration == original.stages[0].maximumDuration)
        #expect(template.isScaleInvariant)
        #expect(template.isRotationInvariant)
        #expect(abs(template.requiredSimilarity - 0.72) < 0.000_001)
        #expect(CustomGestureValidator.validate(candidate).isEmpty)
    }

    @Test("Stale, duplicate, and invalid edits fail before replacing in-memory settings")
    func invalidSavesFailClosed() async throws {
        let store = GestureLibraryConfigurationStore(
            configuration: KeyFlowConfiguration(revision: 5)
        )
        let model = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        await model.startIfNeeded()
        let valid = qualifiedDefinition()

        await #expect(throws: GestureLibraryPersistenceError.configurationChanged) {
            try await model.persistCustomGestures([valid], expectedRevision: 4)
        }

        await #expect(throws: GestureLibraryPersistenceError.duplicateIdentifier) {
            try await model.persistCustomGestures([valid, valid], expectedRevision: 5)
        }

        var invalid = valid
        invalid.action = nil
        await #expect(throws: (any Error).self) {
            try await model.persistCustomGestures([invalid], expectedRevision: 5)
        }

        #expect(model.revision == 5)
        #expect(model.gestureSettings.customGestures.isEmpty)
        #expect(await store.savedConfigurations().isEmpty)
    }

    @Test("Library enable, duplicate, and delete operations preserve safe status")
    func libraryOperations() async throws {
        var definition = qualifiedDefinition()
        definition.isEnabled = false
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        let store = GestureLibraryConfigurationStore(
            configuration: KeyFlowConfiguration(revision: 8, gestureSettings: settings)
        )
        let model = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        await model.startIfNeeded()
        let library = GestureLibraryModel(appModel: model)

        await library.setEnabled(true, id: definition.id)
        #expect(library.selectedDefinition?.isEnabled == true)

        await library.duplicate(id: definition.id)
        let copy = try #require(library.definitions.first { $0.id != definition.id })
        #expect(!copy.isEnabled)
        #expect(copy.displayName.hasSuffix(" Copy"))

        await library.delete(id: definition.id)
        #expect(library.definitions.map(\.id) == [copy.id])
        #expect(model.gestureSettings.customGestures.map(\.id) == [copy.id])
    }

    @Test("Deletion remains available for a legacy gesture rejected by the current validator")
    func legacyGestureCanBeDeleted() async throws {
        let valid = qualifiedDefinition()
        var legacyInvalid = qualifiedDefinition()
        legacyInvalid.id = UUID()
        legacyInvalid.displayName = "Legacy Invalid Gesture"
        legacyInvalid.action = nil
        var settings = GestureSettings.default
        settings.customGestures = [valid, legacyInvalid]
        let store = GestureLibraryConfigurationStore(
            configuration: KeyFlowConfiguration(revision: 9, gestureSettings: settings)
        )
        let model = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        await model.startIfNeeded()
        let library = GestureLibraryModel(appModel: model)

        await library.delete(id: legacyInvalid.id)

        #expect(library.errorMessage == nil)
        #expect(library.statusMessage == "Gesture deleted.")
        #expect(library.definitions.map(\.id) == [valid.id])
        #expect(model.gestureSettings.customGestures.map(\.id) == [valid.id])
        #expect(model.revision == 10)
    }

    @Test("Library and complete Studio render at the production minimum")
    func rendering() async throws {
        var settings = GestureSettings.default
        settings.customGestures = [qualifiedDefinition()]
        let store = GestureLibraryConfigurationStore(
            configuration: KeyFlowConfiguration(gestureSettings: settings)
        )
        let appModel = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        await appModel.startIfNeeded()
        let library = GestureLibraryModel(appModel: appModel)
        let libraryView = GestureLibraryView(
            library: library,
            onCreate: {},
            onTest: { _ in },
            onReteach: { _ in }
        )
        .frame(width: 820, height: 560)
        let studio = GestureStudioWindow(appModel: appModel)
            .environmentObject(appModel)
            .frame(width: 820, height: 560)
        let editor = GestureDefinitionEditorView(
            definition: try qualifiedShapeDefinition(),
            library: library,
            onReteach: { _ in }
        )
        .frame(width: 680, height: 580)

        #expect(ImageRenderer(content: libraryView).cgImage != nil)
        #expect(ImageRenderer(content: studio).cgImage != nil)
        #expect(ImageRenderer(content: editor).cgImage != nil)
    }

    @Test("Only one enabled gesture can own an early reservation domain")
    func earlyReservationOwnership() async throws {
        var owner = qualifiedDefinition()
        owner.coexistence = .earlyReservation
        owner.stages[0].initialZone = .center
        var candidate = qualifiedDefinition()
        candidate.id = UUID()
        candidate.displayName = "Four-Finger Left"
        candidate.coexistence = .earlyReservation
        candidate.stages[0].initialZone = .center
        candidate.stages[0].primitive = .translation(
            direction: .left,
            activationDistance: 0.06,
            minimumDirectionalAlignment: 0.88
        )
        var settings = GestureSettings.default
        settings.customGestures = [owner]
        let model = AppModel(
            repository: GestureLibraryConfigurationStore(
                configuration: KeyFlowConfiguration(gestureSettings: settings)
            ),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        await model.startIfNeeded()

        let report = try #require(model.gestureConflictReport(for: candidate))

        #expect(report.outcome == .blocked)
        #expect(report.conflicts.first?.title == "Start zone already reserved")
        #expect(report.conflicts.first?.otherGestureID == owner.id)
    }

    fileprivate func qualifiedDefinition() -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: "Four-Finger Right",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.06,
                        minimumDirectionalAlignment: 0.88
                    )
                )
            ],
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }

    fileprivate func qualifiedShapeDefinition() throws -> CustomGestureDefinition {
        let points = (0..<8).map { index in
            NormalizedPoint(
                x: 0.25 + Double(index) * 0.04,
                y: index < 4 ? 0.3 : 0.3 + Double(index - 3) * 0.05
            )
        }
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [points, points, points],
            isScaleInvariant: true,
            isRotationInvariant: false
        )
        return CustomGestureDefinition(
            isEnabled: true,
            displayName: "Flexible Path",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: .shape(template))],
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }
}

/// Render variants run in the serial render pass (see Scripts/test.sh).
@Suite("Gesture Library rendering", .serialized)
@MainActor
struct GestureLibraryRenderTests {
    @Test("The Library inspector renders enabled, off, and shape gestures in every variant")
    func inspectorVariants() async throws {
        let fixtures = GestureLibraryPersistenceTests()
        var off = fixtures.qualifiedDefinition()
        off.id = UUID()
        off.displayName = "Off Gesture"
        off.isEnabled = false
        var settings = GestureSettings.default
        settings.customGestures = [fixtures.qualifiedDefinition(), off, try fixtures.qualifiedShapeDefinition()]
        let appModel = AppModel(
            repository: GestureLibraryConfigurationStore(
                configuration: KeyFlowConfiguration(gestureSettings: settings)),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        await appModel.startIfNeeded()
        let library = GestureLibraryModel(appModel: appModel)
        library.reload()
        #expect(library.definitions.count == 3)
        for definition in library.definitions {
            library.selectedDefinitionID = definition.id
            let view = GestureLibraryView(library: library, onCreate: {}, onTest: { _ in }, onReteach: { _ in })
            for variant in renderVariants {
                let size = renderedFittingSize(of: view, size: variant.size, appearance: variant.appearance)
                #expect(size.height > 0)
            }
        }
    }
}

private actor GestureLibraryConfigurationStore: ConfigurationStoring {
    private var configuration: KeyFlowConfiguration
    private var saves: [KeyFlowConfiguration] = []

    init(configuration: KeyFlowConfiguration) {
        self.configuration = configuration
    }

    func load() async throws -> KeyFlowConfiguration { configuration }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
        saves.append(configuration)
    }

    func savedConfigurations() -> [KeyFlowConfiguration] { saves }
}
