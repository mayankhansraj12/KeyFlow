import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@Suite("Gesture Studio creator", .serialized)
@MainActor
struct GestureCreatorModelTests {
    @Test("Creator waits for provider startup and connects automatically")
    func providerStartupRace() throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        let creator = GestureCreatorModel(appModel: appModel)

        creator.start(maximumFramesPerSecond: 60)

        #expect(!creator.isInspecting)
        #expect(creator.touchInputStatusTitle == "Touch input starting…")
        #expect(runtime.lastInspectionSessionID == nil)

        runtime.onMultitouchStatus?(.running)

        #expect(creator.isInspecting)
        #expect(creator.touchInputStatusTitle == "Touch input ready")
        #expect(runtime.lastInspectionSessionID != nil)
        creator.stop()
    }

    @Test("Creator exposes the provider failure reason")
    func providerFailureReason() {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)

        runtime.onMultitouchStatus?(.failed(.defaultDeviceUnavailable))

        #expect(creator.touchInputStatusTitle == "Touch input could not start")
        #expect(creator.touchInputStatusDetail == "No compatible trackpad found")
        #expect(!creator.isInspecting)
        creator.stop()
    }

    @Test("Positive examples qualify immediately without a negative-capture stage")
    func guidedQualification() throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var timestamp: TimeInterval = 1
        var projector = GestureLiveTouchProjector(sessionID: sessionID)

        record(
            creator: creator,
            runtime: runtime,
            sessionID: sessionID,
            projector: &projector,
            timestamp: &timestamp,
            translationX: 0.08
        )
        #expect(creator.inferredPattern?.intent == .translation(.right))
        #expect(creator.supportedActivations == [.discrete, .continuousOneAxis])
        creator.activation = .continuousOneAxis

        for distance in [0.1, 0.12] {
            record(
                creator: creator,
                runtime: runtime,
                sessionID: sessionID,
                projector: &projector,
                timestamp: &timestamp,
                translationX: distance
            )
        }
        #expect(creator.stage == .qualified)
        #expect(creator.derivedGesture != nil)
        #expect(creator.testReport?.outcome == .passed)
        #expect(creator.qualifiedDefinition?.qualification.state == .qualified)
        #expect(creator.qualifiedDefinition?.qualification.verificationLevel == .positiveExamplesOnly)
        #expect(creator.qualifiedDefinition?.activation == .continuousOneAxis)
        #expect(creator.qualifiedDefinition?.isEnabled == false)
        #expect(creator.qualifiedDefinition?.action == nil)
        #expect(creator.attemptResults.count == 3)
        let allAttemptsPassed = creator.attemptResults.allSatisfy { $0.verdict.isSuccess }
        #expect(allAttemptsPassed)
        #expect(appModel.gestureSettings.customGestures.isEmpty)
        #expect(runtime.snapshots.isEmpty)

        creator.stop()
        #expect(creator.positiveExamples.isEmpty)
        #expect(creator.qualifiedDefinition == nil)
        #expect(runtime.inspectionFinishCount == 1)
    }

    @Test("The first capture learns direction and a contradictory repeat is rejected")
    func wrongDirectionRejectedImmediately() throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        var timestamp: TimeInterval = 1

        record(
            creator: creator,
            runtime: runtime,
            sessionID: sessionID,
            projector: &projector,
            timestamp: &timestamp,
            translationX: 0.1
        )
        record(
            creator: creator,
            runtime: runtime,
            sessionID: sessionID,
            projector: &projector,
            timestamp: &timestamp,
            translationX: -0.1
        )

        #expect(creator.inferredPattern?.intent == .translation(.right))
        #expect(creator.positiveExamples.count == 1)
        #expect(creator.stage == .positiveExamples)
        #expect(creator.latestAttemptResult?.verdict == .rejected)
        #expect(creator.latestAttemptResult?.detail.contains("Move right") == true)
        #expect(!creator.isArmed)
        creator.stop()
    }

    @Test("Attempt sequence numbers remain monotonic when accepted evidence is discarded")
    func monotonicAttemptSequence() throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        var timestamp: TimeInterval = 1

        record(
            creator: creator,
            runtime: runtime,
            sessionID: sessionID,
            projector: &projector,
            timestamp: &timestamp,
            translationX: 0.1
        )
        record(
            creator: creator,
            runtime: runtime,
            sessionID: sessionID,
            projector: &projector,
            timestamp: &timestamp,
            translationX: -0.1
        )
        creator.discardLastExample()
        record(
            creator: creator,
            runtime: runtime,
            sessionID: sessionID,
            projector: &projector,
            timestamp: &timestamp,
            translationX: 0.11
        )

        #expect(creator.attemptResults.map(\.sequenceNumber) == [2, 3])
        #expect(Set(creator.attemptResults.map(\.sequenceNumber)).count == creator.attemptResults.count)
        creator.stop()
    }

    @Test("Refinement returns directly to teaching recovery")
    func refinementEvidenceRecovery() throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        var timestamp: TimeInterval = 1

        for distance in [0.08, 0.1, 0.12] {
            record(
                creator: creator,
                runtime: runtime,
                sessionID: sessionID,
                projector: &projector,
                timestamp: &timestamp,
                translationX: distance
            )
        }
        creator.stage = .needsRefinement

        #expect(creator.exampleProgressTitle == "Positive examples")
        #expect(creator.currentExampleTarget == GestureDefinitionDeriver.requiredSimpleExampleCount)
        #expect(creator.canReviseTeachingExamples)

        creator.reviseTeachingExamples()

        #expect(creator.stage == .positiveExamples)
        #expect(creator.exampleProgressTitle == "Positive examples")
        #expect(creator.positiveExamples.count == 2)
        #expect(creator.derivedGesture == nil)
        creator.stop()
    }

    @Test("Setup starts without a selected pattern and preserves low-contact safety limits")
    func captureFirstSetup() {
        let creator = GestureCreatorModel(
            appModel: AppModel(
                repository: InMemoryConfigurationStore(),
                permissionService: ActionAreaPermissionService(),
                loginItemService: ActionAreaLoginItemService(),
                runtime: MockRuntimeController()
            ))

        #expect(creator.inferredPattern == nil)
        #expect(creator.selectedIntent == nil)
        #expect(creator.supportedActivations == [.discrete])

        creator.coexistence = .earlyReservation
        creator.updateFingerCount(1)
        #expect(creator.fingerCount == 1)
        #expect(creator.supportedActivations == [.discrete])
        #expect(creator.coexistence == .lateSuppression)
    }

    @Test("Recording waits for a full release and rejects a cancelled session")
    func releaseGateAndCancellation() throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        let active = projector.project(frame(timestamp: 1, x: 0.4))
        runtime.onLiveTouchSnapshot?(active)

        creator.begin()
        #expect(creator.isArmed)
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: 1.05, x: nil)))
        #expect(creator.positiveExamples.isEmpty)
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: 1.1, x: 0.4, duplicateIdentity: true)))

        #expect(!creator.isArmed)
        #expect(creator.positiveExamples.isEmpty)
        #expect(creator.statusMessage.contains("rejected safely"))
        creator.stop()
    }

    @Test("Recording waits for all selected fingers to arrive")
    func staggeredContactPlacement() throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        #expect(creator.isArmed)
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)

        for contactCount in 1...3 {
            runtime.onLiveTouchSnapshot?(
                projector.project(
                    frame(timestamp: 1 + Double(contactCount) * 0.05, contactCount: contactCount, x: 0.4)
                )
            )
            #expect(creator.isArmed)
            #expect(creator.positiveExamples.isEmpty)
        }

        runtime.onLiveTouchSnapshot?(
            projector.project(frame(timestamp: 1.2, contactCount: 4, x: 0.4))
        )
        runtime.onLiveTouchSnapshot?(
            projector.project(frame(timestamp: 1.3, contactCount: 4, x: 0.5))
        )
        runtime.onLiveTouchSnapshot?(
            projector.project(frame(timestamp: 1.4, contactCount: 0, x: 0.5))
        )

        #expect(creator.positiveExamples.count == 1)
        #expect(creator.stage == .positiveExamples)
        #expect(!creator.isArmed)
        #expect(creator.latestAttemptResult?.verdict == .accepted)
        creator.stop()
    }

    @Test("One- and two-finger examples can be recorded", arguments: [1, 2])
    func lowerFingerCountRecording(fingerCount: Int) throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)
        creator.updateFingerCount(fingerCount)
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)

        for contactCount in 1...fingerCount {
            runtime.onLiveTouchSnapshot?(
                projector.project(
                    frame(
                        timestamp: 1 + Double(contactCount) * 0.05,
                        contactCount: contactCount,
                        x: 0.4
                    )
                )
            )
        }
        runtime.onLiveTouchSnapshot?(
            projector.project(frame(timestamp: 1.2, contactCount: fingerCount, x: 0.5))
        )
        runtime.onLiveTouchSnapshot?(
            projector.project(frame(timestamp: 1.3, contactCount: 0, x: 0.5))
        )

        #expect(creator.positiveExamples.count == 1)
        #expect(creator.fingerCount == fingerCount)
        creator.stop()
    }

    @Test("Capture-first creator and learned pattern render at supported sizes")
    func creatorRendering() throws {
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        var timestamp: TimeInterval = 1
        record(
            creator: creator,
            runtime: runtime,
            sessionID: sessionID,
            projector: &projector,
            timestamp: &timestamp,
            translationX: 0.1
        )

        let minimum = GestureCreatorView(creator: creator)
            .frame(width: 820, height: 560)
        let production = GestureCreatorView(creator: creator)
            .frame(width: 1100, height: 720)

        #expect(ImageRenderer(content: minimum).cgImage != nil)
        #expect(ImageRenderer(content: production).cgImage != nil)
        creator.stop()
    }

    @Test("Capture-first setup exposes free-form size matching before recording")
    func setupSizeMatchingRendering() {
        let creator = GestureCreatorModel(
            appModel: AppModel(
                repository: InMemoryConfigurationStore(),
                permissionService: ActionAreaPermissionService(),
                loginItemService: ActionAreaLoginItemService(),
                runtime: MockRuntimeController()
            ))
        creator.shapeIsScaleInvariant = true

        let view = GestureCreatorView(creator: creator)
            .frame(width: 1100, height: 720)

        #expect(creator.canEditSetup)
        #expect(creator.shapeIsScaleInvariant)
        #expect(ImageRenderer(content: view).cgImage != nil)
    }

    @Test("Rejected attempt evidence renders with detailed recovery guidance")
    func rejectedAttemptRendering() {
        let result = GestureCreatorAttemptResult(
            sequenceNumber: 1,
            expectation: .shouldMatch,
            verdict: .rejected,
            title: "Example rejected",
            detail: "Move right: directional match was -100%; minimum 55%.",
            metrics: nil
        )
        let view = GestureCreatorAttemptEvidenceView(results: [result])
            .frame(width: 760, height: 180)

        #expect(ImageRenderer(content: view).cgImage != nil)
    }

    @Test("Qualified creator save is atomic and clears in-memory evidence")
    func qualifiedSave() async {
        let store = CreatorConfigurationStore(configuration: KeyFlowConfiguration(revision: 4))
        let appModel = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: MockRuntimeController()
        )
        await appModel.startIfNeeded()
        let creator = GestureCreatorModel(appModel: appModel)
        creator.stage = .qualified
        creator.qualifiedDefinition = CustomGestureDefinition(
            displayName: "Move Right",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.06,
                        minimumDirectionalAlignment: 0.86
                    )
                )
            ],
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
        creator.selectActionKind(.toggleMute)

        await creator.saveQualifiedDefinition(enabled: true)

        #expect(creator.stage == .saved)
        #expect(creator.positiveExamples.isEmpty)
        #expect(appModel.gestureSettings.customGestures.count == 1)
        #expect(appModel.gestureSettings.customGestures.first?.isEnabled == true)
        #expect(appModel.revision == 5)
    }

    @Test("Editing re-teaches one existing gesture and replaces it atomically")
    func editAndReteachExistingGesture() async throws {
        let originalID = UUID()
        let original = CustomGestureDefinition(
            id: originalID,
            isEnabled: true,
            displayName: "Existing Gesture",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.06,
                        minimumDirectionalAlignment: 0.86
                    )
                )
            ],
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 3,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            revision: 7,
            userOrder: 4
        )
        var settings = GestureSettings.default
        settings.customGestures = [original]
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: CreatorConfigurationStore(
                configuration: KeyFlowConfiguration(revision: 12, gestureSettings: settings)
            ),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        await appModel.startIfNeeded()
        runtime.onMultitouchStatus?(.running)
        let creator = GestureCreatorModel(appModel: appModel)

        creator.prepareForEditing(original)
        #expect(creator.editingDefinitionID == originalID)
        #expect(creator.displayName == "Existing Gesture")
        #expect(creator.selectedActionKind == .toggleMute)
        #expect(appModel.gestureSettings.customGestures == [original])

        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        let sessionID = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        var timestamp: TimeInterval = 1
        for distance in [0.08, 0.1, 0.12] {
            record(
                creator: creator,
                runtime: runtime,
                sessionID: sessionID,
                projector: &projector,
                timestamp: &timestamp,
                translationX: distance
            )
        }

        #expect(creator.stage == .qualified)
        #expect(creator.qualifiedDefinition?.id == originalID)
        #expect(creator.qualifiedDefinition?.revision == 7)
        #expect(creator.qualifiedDefinition?.userOrder == 4)
        #expect(appModel.gestureSettings.customGestures == [original])

        await creator.saveQualifiedDefinition(enabled: true)

        #expect(creator.stage == .saved)
        #expect(appModel.gestureSettings.customGestures.count == 1)
        #expect(appModel.gestureSettings.customGestures.first?.id == originalID)
        #expect(appModel.gestureSettings.customGestures.first?.revision == 8)
        #expect(appModel.gestureSettings.customGestures.first?.userOrder == 4)
        #expect(appModel.revision == 13)
        creator.stop()
    }

    @Test("Free Transform combines position, size, and orientation independence")
    func freeTransformSetup() {
        let creator = GestureCreatorModel(
            appModel: AppModel(
                repository: InMemoryConfigurationStore(),
                permissionService: ActionAreaPermissionService(),
                loginItemService: ActionAreaLoginItemService(),
                runtime: MockRuntimeController()
            ))
        creator.coexistence = .earlyReservation

        creator.usesFreeTransform = true

        #expect(creator.shapeIsScaleInvariant)
        #expect(creator.shapeIsRotationInvariant)
        #expect(creator.usesFreeTransform)
        #expect(creator.coexistence == .lateSuppression)

        creator.usesFreeTransform = false

        #expect(!creator.shapeIsScaleInvariant)
        #expect(!creator.shapeIsRotationInvariant)
    }

    private func record(
        creator: GestureCreatorModel,
        runtime: MockRuntimeController,
        sessionID: UUID,
        projector: inout GestureLiveTouchProjector,
        timestamp: inout TimeInterval,
        translationX: Double,
        translationY: Double = 0
    ) {
        creator.armNextExample()
        #expect(projector.sessionID == sessionID)
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: timestamp, x: 0.4, y: 0.48)))
        timestamp += 0.1
        runtime.onLiveTouchSnapshot?(
            projector.project(
                frame(
                    timestamp: timestamp,
                    x: 0.4 + translationX,
                    y: 0.48 + translationY
                )
            )
        )
        timestamp += 0.1
        runtime.onLiveTouchSnapshot?(projector.project(frame(timestamp: timestamp, x: nil)))
        timestamp += 0.1
    }

    private func frame(
        timestamp: TimeInterval,
        x: Double?,
        y: Double = 0.48,
        duplicateIdentity: Bool = false
    ) -> RawTouchFrame {
        RawTouchFrame(
            points: x.map { coordinate in
                (1...4).map { index in
                    RawTouchPoint(
                        identifier: duplicateIdentity ? 1 : Int32(index),
                        state: 4,
                        x: coordinate + Double(index) * 0.01,
                        y: y + Double(index % 2) * 0.04,
                        size: 0.5
                    )
                }
            } ?? [],
            timestamp: timestamp
        )
    }

    private func frame(
        timestamp: TimeInterval,
        contactCount: Int,
        x: Double
    ) -> RawTouchFrame {
        RawTouchFrame(
            points: (0..<contactCount).map { offset in
                let index = offset + 1
                return RawTouchPoint(
                    identifier: Int32(index),
                    state: 4,
                    x: x + Double(index) * 0.01,
                    y: 0.48 + Double(index % 2) * 0.04,
                    size: 0.5
                )
            },
            timestamp: timestamp
        )
    }
}

private actor CreatorConfigurationStore: ConfigurationStoring {
    private var configuration: KeyFlowConfiguration

    init(configuration: KeyFlowConfiguration) {
        self.configuration = configuration
    }

    func load() async throws -> KeyFlowConfiguration { configuration }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
    }
}
