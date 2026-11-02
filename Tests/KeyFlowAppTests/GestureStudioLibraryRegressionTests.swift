import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Gesture Studio library and qualification regressions", .serialized)
@MainActor
struct GestureStudioLibraryRegressionTests {
    // MARK: Editing and requalification (ST-6, ST-15)

    @Test("An edited gesture stops running until Test Lab requalifies it")
    func editedGestureRequalifiesInTestLab() async throws {
        let original = definition(name: "Swipe Right", primitive: rightSwipe, enabled: true)
        let (appModel, runtime) = await makeAppModel(definitions: [original])
        let library = GestureLibraryModel(appModel: appModel)
        let editor = GestureDefinitionEditorModel(definition: original)
        editor.updateFingerCount(5)
        #expect(editor.requiresRetest)

        #expect(await library.saveDefinition(try editor.preparedDefinition()))
        let edited = try #require(appModel.gestureSettings.customGestures.first)
        #expect(edited.qualification.state == .needsRetest)
        #expect(edited.isEnabled)
        #expect(runtime.snapshots.last?.compiledCustomGestures.compiledCount == 0)

        let test = SavedGestureTestModel(appModel: appModel, definitionID: original.id)
        test.start(maximumFramesPerSecond: 60)
        #expect(test.isInspecting)
        #expect(test.needsRequalification)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))
        for (index, deltaX) in [0.1, 0.11, -0.1, 0.1, 0.12, 0.09].enumerated() {
            test.arm(.shouldMatch)
            swipe(runtime: runtime, projector: &projector, start: Double(index + 1), contacts: 5, deltaX: deltaX)
            if index == 2 { #expect(test.requalificationPositivePasses == 0) }
        }
        await test.pendingRequalification?.value

        let requalified = try #require(appModel.gestureSettings.customGestures.first)
        #expect(requalified.qualification.state == .qualified)
        #expect(requalified.qualification.testedSampleCount == 3)
        #expect(requalified.fingerRange == CustomGestureFingerRange(minimum: 5, maximum: 5))
        #expect(runtime.snapshots.last?.compiledCustomGestures.compiledCount == 1)
        #expect(test.statusMessage.contains("requalified"))
        library.reload()
        #expect(library.runtimeStatus(for: requalified) == .running)
        test.stop()
    }

    @Test("Name-only edits keep qualification and the stored shape tolerance")
    func nameOnlyEditKeepsQualification() throws {
        let original = try shapeDefinition(requiredSimilarity: 1)
        let editor = GestureDefinitionEditorModel(definition: original)

        editor.displayName = "Renamed Path"
        let renamed = try editor.preparedDefinition()
        editor.shapeMatchThresholdPercentage = 30
        let loosened = try editor.preparedDefinition()

        #expect(renamed.qualification == original.qualification)
        #expect(renamed.stages == original.stages)
        #expect(editor.requiresRetest)
        #expect(loosened.qualification.state == .needsRetest)
        let template = try #require(loosened.stages.first?.primitive.shapeTemplate)
        #expect(abs(template.requiredSimilarity - 0.5) < 0.000_1)
        #expect(GestureMatchThresholdControl.range == 50...99)
    }

    // MARK: Persistence and runtime status (ST-8, ST-11)

    @Test("An unsupported stored gesture passes through unrelated saves untouched")
    func unsupportedEntryDoesNotBlockSaves() async throws {
        let valid = definition(name: "Swipe Right", primitive: rightSwipe, enabled: false)
        let unsupported = CustomGestureDefinition(
            displayName: "From a Newer Version",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: .unsupported(kind: "future"))],
            qualification: CustomGestureQualification(state: .qualified, testedSampleCount: 3)
        )
        let (appModel, _) = await makeAppModel(definitions: [valid, unsupported])
        let library = GestureLibraryModel(appModel: appModel)

        await library.duplicate(id: valid.id)
        await library.setEnabled(true, id: valid.id)

        #expect(library.errorMessage == nil)
        #expect(appModel.gestureSettings.customGestures.count == 3)
        #expect(appModel.gestureSettings.customGestures.contains(unsupported))
        #expect(appModel.gestureSettings.customGestures.first { $0.id == valid.id }?.isEnabled == true)
    }

    @Test("A gesture the compiler rejects is never shown or enabled as working")
    func deadGestureIsNotShownRunning() async throws {
        var outdated = definition(name: "Old Recognizer", primitive: rightSwipe, enabled: true)
        outdated.qualification.algorithmVersion = 0
        var outdatedDisabled = definition(name: "Old And Off", primitive: leftSwipe, enabled: false)
        outdatedDisabled.qualification.algorithmVersion = 0
        var invalid = definition(name: "Invalid", primitive: rightSwipe, enabled: false)
        invalid.stages[0].primitive = .translation(
            direction: .up,
            activationDistance: 0.05,
            minimumDirectionalAlignment: 0.2
        )
        let (appModel, _) = await makeAppModel(definitions: [outdated, outdatedDisabled, invalid])
        let library = GestureLibraryModel(appModel: appModel)

        #expect(library.runtimeStatus(for: outdated) == .needsRetest)
        #expect(outdatedDisabled.qualificationLabel == "Needs Retest")
        await library.setEnabled(true, id: outdatedDisabled.id)
        #expect(library.errorMessage?.contains("recognizer changed") == true)
        #expect(library.conflictReport(for: invalid) == nil)
        await library.setEnabled(true, id: invalid.id)
        #expect(library.errorMessage != nil)
        #expect(appModel.gestureSettings.customGestures.filter(\.isEnabled).map(\.id) == [outdated.id])
    }

    // MARK: Re-teaching (ST-12, ST-13)

    @Test("A sequence cannot be re-taught as a single gesture")
    func sequenceCannotBeRetaught() async {
        let hold = CustomGestureStage(primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03))
        var sequence = definition(name: "Hold Then Right", primitive: rightSwipe, enabled: false)
        sequence.stages = [hold, CustomGestureStage(primitive: rightSwipe)]
        sequence.activation = .staged
        let (appModel, _) = await makeAppModel(definitions: [sequence])
        let creator = GestureCreatorModel(appModel: appModel)

        #expect(!creator.prepareForEditing(sequence))
        #expect(creator.editingDefinitionID == nil)
        #expect(!GestureDefinitionEditorModel(definition: sequence).canReteach)
    }

    @Test("Re-teaching refuses to overwrite a rename made meanwhile in My Gestures")
    func reteachRefusesStaleOriginal() async throws {
        let original = definition(name: "Swipe Right", primitive: rightSwipe, enabled: true)
        let (appModel, runtime) = await makeAppModel(definitions: [original])
        let library = GestureLibraryModel(appModel: appModel)
        let creator = GestureCreatorModel(appModel: appModel)
        #expect(creator.prepareForEditing(original))
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))
        for (index, deltaX) in [0.1, 0.11, 0.12].enumerated() {
            creator.armNextExample()
            swipe(runtime: runtime, projector: &projector, start: Double(index + 1), deltaX: deltaX)
        }
        #expect(creator.stage == .qualified)

        await library.saveMetadata(
            id: original.id,
            name: "Renamed Meanwhile",
            action: ActionDefinition(kind: .toggleMute, value: "")
        )
        await creator.saveQualifiedDefinition(enabled: false)

        #expect(creator.stage == .qualified)
        #expect(creator.saveError?.contains("changed in My Gestures") == true)
        #expect(appModel.gestureSettings.customGestures.first?.displayName == "Renamed Meanwhile")
        creator.reset()
        #expect(creator.displayName == "Renamed Meanwhile")
        creator.stop()
    }

    // MARK: Test Lab candidates (ST-14) and sequence composition (ST-7)

    @Test("Test Lab tests a continuous gesture that has no action yet")
    func continuousGestureTestsWithoutAction() async throws {
        var slide = definition(
            name: "Slide Up",
            primitive: .translation(
                direction: .up,
                activationDistance: 0.04,
                minimumDirectionalAlignment: 0.8
            ), enabled: false)
        slide.activation = .continuousOneAxis
        slide.action = nil
        let (appModel, runtime) = await makeAppModel(definitions: [slide])
        let test = SavedGestureTestModel(appModel: appModel, definitionID: slide.id)
        test.start(maximumFramesPerSecond: 60)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))

        test.arm(.shouldMatch)
        #expect(test.isArmed)
        swipe(runtime: runtime, projector: &projector, start: 1, deltaX: 0, deltaY: 0.1)

        #expect(test.attempts.last?.passed == true)
        test.stop()
    }

    @Test("A sequence identical to an enabled one is refused before any attempt")
    func composeChecksConflictsBeforeAttempts() async {
        let holdPrimitive = CustomGesturePrimitive.hold(minimumDuration: 0.2, maximumMovement: 0.03)
        let hold = definition(name: "Hold", primitive: holdPrimitive, enabled: true)
        let move = definition(name: "Move Right", primitive: rightSwipe, enabled: false)
        var existing = definition(name: "Existing Sequence", primitive: holdPrimitive, enabled: true)
        existing.stages = [hold.stages[0], move.stages[0]]
        existing.activation = .staged
        let (appModel, _) = await makeAppModel(definitions: [hold, move])
        let builder = CompoundGestureBuilderModel(appModel: appModel)
        builder.selectSource(hold.id, at: 0)
        builder.selectSource(move.id, at: 1)

        builder.compose()
        #expect(builder.stage == .qualifying)
        builder.reset()

        try? await appModel.persistCustomGestures([hold, move, existing], expectedRevision: appModel.revision)
        builder.reloadSources()
        builder.selectSource(hold.id, at: 0)
        builder.selectSource(move.id, at: 1)
        builder.compose()

        #expect(builder.stage == .configure)
        #expect(builder.draft == nil)
        #expect(builder.statusMessage.contains("Indistinguishable"))
    }

    // MARK: Reservations (ST-9)

    @Test("The macOS reservation table covers multi-finger system gestures")
    func reservationTableCoversMacOS() async {
        let (appModel, _) = await makeAppModel(definitions: [])
        let reservations = appModel.gestureStudioReservations.map { ($0.fingerCount, $0.family) }

        for (fingers, family) in [
            (3, GestureReservationFamily.tap), (4, .anyTranslation), (4, .scale), (5, .scale),
        ] {
            #expect(reservations.contains { $0 == (fingers, family) })
        }
    }

    // MARK: Fixtures

    private var rightSwipe: CustomGesturePrimitive {
        .translation(direction: .right, activationDistance: 0.04, minimumDirectionalAlignment: 0.8)
    }

    private var leftSwipe: CustomGesturePrimitive {
        .translation(direction: .left, activationDistance: 0.04, minimumDirectionalAlignment: 0.8)
    }

    private func makeAppModel(
        definitions: [CustomGestureDefinition]
    ) async -> (AppModel, MockRuntimeController) {
        var settings = GestureSettings.default
        settings.customGestures = definitions
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: LibraryRegressionStore(
                configuration: KeyFlowConfiguration(revision: 6, gestureSettings: settings)
            ),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        await appModel.startIfNeeded()
        runtime.onMultitouchStatus?(.running)
        return (appModel, runtime)
    }

    private func definition(
        name: String,
        primitive: CustomGesturePrimitive,
        enabled: Bool
    ) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: enabled,
            displayName: name,
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: primitive)],
            action: .supported(ActionDefinition(kind: .playPause, value: "")),
            qualification: CustomGestureQualification(state: .qualified, testedSampleCount: 3),
            revision: 2
        )
    }

    private func shapeDefinition(requiredSimilarity: Double) throws -> CustomGestureDefinition {
        let points = (0..<8).map { index in
            NormalizedPoint(x: 0.25 + Double(index) * 0.04, y: index < 4 ? 0.3 : 0.3 + Double(index - 3) * 0.05)
        }
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [points, points, points],
            isScaleInvariant: true,
            isRotationInvariant: false,
            requiredSimilarity: requiredSimilarity
        )
        return CustomGestureDefinition(
            displayName: "Path",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: .shape(template))],
            qualification: CustomGestureQualification(state: .qualified, testedSampleCount: 5)
        )
    }

    /// Fingers land 30 ms apart, move, then lift 17 ms apart.
    private func swipe(
        runtime: MockRuntimeController,
        projector: inout GestureLiveTouchProjector,
        start: TimeInterval,
        contacts: Int = 4,
        deltaX: Double,
        deltaY: Double = 0
    ) {
        for landed in 1...contacts {
            deliver(runtime, &projector, frame(timestamp: start + Double(landed - 1) * 0.03, contacts: landed))
        }
        let landedAt = start + Double(contacts - 1) * 0.03
        for step in 1...2 {
            let progress = Double(step) / 2
            deliver(
                runtime,
                &projector,
                frame(
                    timestamp: landedAt + 0.05 * Double(step),
                    contacts: contacts,
                    x: 0.4 + deltaX * progress,
                    y: 0.45 + deltaY * progress
                )
            )
        }
        for remaining in stride(from: contacts - 1, through: 0, by: -1) {
            let timestamp = landedAt + 0.15 + Double(contacts - 1 - remaining) * 0.017
            deliver(
                runtime, &projector, frame(timestamp: timestamp, contacts: remaining, x: 0.4 + deltaX, y: 0.45 + deltaY)
            )
        }
    }

    private func deliver(
        _ runtime: MockRuntimeController,
        _ projector: inout GestureLiveTouchProjector,
        _ frame: RawTouchFrame
    ) {
        runtime.onLiveTouchSnapshot?(projector.project(frame))
    }

    private func frame(timestamp: TimeInterval, contacts: Int, x: Double = 0.4, y: Double = 0.45) -> RawTouchFrame {
        RawTouchFrame(
            points: (0..<contacts).map { offset in
                let index = offset + 1
                return RawTouchPoint(
                    identifier: Int32(index),
                    state: 4,
                    x: x + Double(index) * 0.01,
                    y: y + Double(index % 2) * 0.04,
                    size: 0.5
                )
            },
            timestamp: timestamp
        )
    }
}

private actor LibraryRegressionStore: ConfigurationStoring {
    private var configuration: KeyFlowConfiguration

    init(configuration: KeyFlowConfiguration) {
        self.configuration = configuration
    }

    func load() async throws -> KeyFlowConfiguration { configuration }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
    }
}
