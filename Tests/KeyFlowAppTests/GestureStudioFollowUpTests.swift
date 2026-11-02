import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Gesture Studio follow-up regressions", .serialized)
@MainActor
struct GestureStudioFollowUpTests {
    // MARK: Automatic restart after pause and provider loss (NF-3)

    @Test("Live Touch restarts input when KeyFlow is resumed")
    func liveTouchRestartsAfterResume() async throws {
        let (appModel, runtime) = await makeAppModel()
        let studio = GestureStudioModel(appModel: appModel)
        studio.start(maximumFramesPerSecond: 60)
        let firstSession = try #require(runtime.lastInspectionSessionID)

        appModel.setPaused(true)
        endSession(firstSession, runtime: runtime)
        await studio.inspection.pendingResume?.value
        #expect(!studio.isInspecting)
        #expect(studio.statusMessage == "Resume KeyFlow before opening Live Touch.")

        appModel.setPaused(false)

        #expect(studio.isInspecting)
        #expect(runtime.lastInspectionSessionID != firstSession)
        #expect(studio.statusMessage == GestureStudioModel.readyMessage)
        studio.stop()
    }

    @Test("Test Lab restarts input when the trackpad provider returns and keeps testing")
    func testLabRestartsWhenProviderReturns() async throws {
        let swipe = definition(name: "Swipe Right", direction: .right, enabled: true)
        let (appModel, runtime) = await makeAppModel(definitions: [swipe])
        let test = SavedGestureTestModel(appModel: appModel, definitionID: swipe.id)
        test.start(maximumFramesPerSecond: 60)
        let firstSession = try #require(runtime.lastInspectionSessionID)

        runtime.onMultitouchStatus?(.failed(.startFailed))
        endSession(firstSession, runtime: runtime)
        await test.inspection.pendingResume?.value
        #expect(!test.isInspecting)
        #expect(test.statusMessage.contains("unavailable"))

        runtime.onMultitouchStatus?(.running)

        #expect(test.isInspecting)
        #expect(test.statusMessage == SavedGestureTestModel.idleMessage)
        let secondSession = try #require(runtime.lastInspectionSessionID)
        #expect(secondSession != firstSession)
        var projector = GestureLiveTouchProjector(sessionID: secondSession)
        test.arm(.shouldMatch)
        perform(swipe: .right, runtime: runtime, projector: &projector, start: 1)
        #expect(test.attempts.last?.passed == true)
        test.stop()
    }

    @Test("Sequence qualification restarts input when KeyFlow is resumed")
    func sequenceBuilderRestartsAfterResume() async throws {
        let hold = holdDefinition()
        let move = definition(name: "Move Right", direction: .right, enabled: false)
        let (appModel, runtime) = await makeAppModel(definitions: [hold, move])
        let builder = CompoundGestureBuilderModel(appModel: appModel)
        builder.selectSource(hold.id, at: 0)
        builder.selectSource(move.id, at: 1)
        builder.compose()
        #expect(builder.stage == .qualifying)
        builder.start(maximumFramesPerSecond: 60)
        let firstSession = try #require(runtime.lastInspectionSessionID)

        appModel.setPaused(true)
        endSession(firstSession, runtime: runtime)
        await builder.inspection.pendingResume?.value
        #expect(!builder.isInspecting)
        #expect(builder.statusMessage.contains("unavailable"))

        appModel.setPaused(false)

        #expect(builder.isInspecting)
        #expect(runtime.lastInspectionSessionID != firstSession)
        #expect(builder.statusMessage == builder.instructionForNextTest)
        builder.stop()
    }

    @Test("The Creator restarts through the same shared mechanism")
    func creatorRestartsAfterResume() async throws {
        let (appModel, runtime) = await makeAppModel()
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        let firstSession = try #require(runtime.lastInspectionSessionID)

        appModel.setPaused(true)
        endSession(firstSession, runtime: runtime)
        await creator.inspection.pendingResume?.value
        #expect(!creator.isInspecting)
        #expect(creator.touchInputStatusTitle == "Touch input paused")

        appModel.setPaused(false)

        #expect(creator.isInspecting)
        #expect(runtime.lastInspectionSessionID != firstSession)
        creator.stop()
    }

    @Test("Input restarts only while the screen is shown in the frontmost Studio window")
    func restartWaitsForVisibleFrontmostScreen() async throws {
        let (appModel, runtime) = await makeAppModel()
        let studio = GestureStudioModel(appModel: appModel)
        studio.start(maximumFramesPerSecond: 60)
        let firstSession = try #require(runtime.lastInspectionSessionID)

        studio.setWindowActive(false)
        appModel.setPaused(true)
        appModel.setPaused(false)
        #expect(!studio.isInspecting)
        #expect(runtime.lastInspectionSessionID == firstSession)

        studio.setWindowActive(true)
        let secondSession = try #require(runtime.lastInspectionSessionID)
        #expect(studio.isInspecting)
        #expect(secondSession != firstSession)

        studio.stop()
        appModel.setPaused(true)
        appModel.setPaused(false)
        runtime.onMultitouchStatus?(.failed(.startFailed))
        runtime.onMultitouchStatus?(.running)
        #expect(!studio.isInspecting)
        #expect(runtime.lastInspectionSessionID == secondSession)
    }

    @Test("A provider that fails whenever input starts is restarted a bounded number of times")
    func providerRestartsAreBounded() async throws {
        let (appModel, runtime) = await makeAppModel()
        let studio = GestureStudioModel(appModel: appModel)
        studio.start(maximumFramesPerSecond: 60)
        var restarts = 0

        for _ in 0...GestureStudioInspectionController.maximumConsecutiveRestarts {
            let session = try #require(runtime.lastInspectionSessionID)
            runtime.onMultitouchStatus?(.failed(.implausibleFrames))
            endSession(session, runtime: runtime)
            await studio.inspection.pendingResume?.value
            runtime.onMultitouchStatus?(.running)
            if runtime.lastInspectionSessionID != session { restarts += 1 }
        }

        #expect(restarts == GestureStudioInspectionController.maximumConsecutiveRestarts)
        #expect(!studio.isInspecting)
        appModel.setPaused(true)
        appModel.setPaused(false)
        #expect(studio.isInspecting)
        studio.stop()
    }

    // MARK: Requalification keeps conflicts the gesture already had (NF-11)

    @Test("Requalifying an enabled gesture is not refused for a conflict it already had")
    func requalificationKeepsPreexistingConflict() async throws {
        let slide = outdatedSlideUp()
        let (appModel, runtime) = await makeAppModel(definitions: [slide], volumeAdjustment: true)
        #expect(appModel.gestureConflictReport(for: slide)?.outcome == .blocked)
        let test = SavedGestureTestModel(appModel: appModel, definitionID: slide.id)
        test.start(maximumFramesPerSecond: 60)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))

        for attempt in 0..<GestureTestLabEvaluator.requiredPositiveCount {
            test.arm(.shouldMatch)
            perform(swipe: .up, runtime: runtime, projector: &projector, start: Double(attempt + 1))
        }
        await test.pendingRequalification?.value

        let stored = try #require(appModel.gestureSettings.customGestures.first)
        #expect(stored.isQualifiedForCurrentRecognizer)
        #expect(stored.isEnabled)
        #expect(test.statusMessage == "Gesture requalified. It is running again.")
        #expect(runtime.snapshots.last?.compiledCustomGestures.compiledCount == 1)
        test.stop()
    }

    @Test("A built-in gesture enabled during the test still refuses requalification")
    func requalificationRefusesNewBuiltInConflict() async throws {
        let slide = outdatedSlideUp()
        let (appModel, runtime) = await makeAppModel(definitions: [slide])
        #expect(appModel.gestureConflictReport(for: slide)?.outcome == .allowedWithWarning)
        let test = SavedGestureTestModel(appModel: appModel, definitionID: slide.id)
        test.start(maximumFramesPerSecond: 60)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))

        appModel.setVolumeAdjustmentEnabled(true)
        for attempt in 0..<GestureTestLabEvaluator.requiredPositiveCount {
            test.arm(.shouldMatch)
            perform(swipe: .up, runtime: runtime, projector: &projector, start: Double(attempt + 1))
        }
        await test.pendingRequalification?.value

        let stored = try #require(appModel.gestureSettings.customGestures.first)
        #expect(stored.needsRequalification)
        #expect(stored.qualification == slide.qualification)
        #expect(test.statusMessage.contains("now conflicts"))
        test.stop()
    }

    // MARK: Snapshot router entries of freed screens (NF-12)

    @Test("A Studio screen freed without stop() leaves no registered snapshot handler")
    func freedScreenLeavesNoHandler() async throws {
        let (appModel, runtime) = await makeAppModel()
        var studio: GestureStudioModel? = GestureStudioModel(appModel: appModel)
        studio?.start(maximumFramesPerSecond: 60)
        let sessionID = try #require(runtime.lastInspectionSessionID)
        #expect(GestureLiveTouchSnapshotRouter.hasHandler(for: sessionID))
        weak let controller = studio?.inspection

        studio = nil

        #expect(controller == nil)
        #expect(await eventually { !GestureLiveTouchSnapshotRouter.hasHandler(for: sessionID) })
    }

    /// Synchronous on the main actor, so no other test touches the shared
    /// router between these steps.
    @Test("Dispatch prunes a freed owner's handler and offers the lease to waiting screens")
    func dispatchPrunesFreedOwner() throws {
        let sessionID = UUID()
        var owner: RouterProbeOwner? = RouterProbeOwner()
        let waitingScreen = RouterProbeOwner()
        var deliveries = 0
        var releases = 0
        GestureLiveTouchSnapshotRouter.register(sessionID: sessionID, owner: try #require(owner)) { _ in
            deliveries += 1
        }
        GestureLiveTouchSnapshotRouter.observeRelease(by: waitingScreen) { releases += 1 }
        GestureLiveTouchSnapshotRouter.route(stoppedSnapshot(sessionID))
        #expect(deliveries == 1)
        let releasesBeforeFreeing = releases

        owner = nil
        GestureLiveTouchSnapshotRouter.route(stoppedSnapshot(sessionID))

        #expect(deliveries == 1)
        #expect(releases == releasesBeforeFreeing + 1)
        #expect(!GestureLiveTouchSnapshotRouter.hasHandler(for: sessionID))
        GestureLiveTouchSnapshotRouter.stopObservingRelease(by: waitingScreen)
    }

    // MARK: Fixtures

    private func makeAppModel(
        definitions: [CustomGestureDefinition] = [],
        volumeAdjustment: Bool = false
    ) async -> (AppModel, MockRuntimeController) {
        var settings = GestureSettings.default
        settings.customGestures = definitions
        settings.volumeAdjustment.isEnabled = volumeAdjustment
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: InMemoryConfigurationStore(
                configuration: KeyFlowConfiguration(revision: 3, gestureSettings: settings)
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
        direction: GestureTranslationDirection,
        enabled: Bool
    ) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: enabled,
            displayName: name,
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: direction,
                        activationDistance: 0.04,
                        minimumDirectionalAlignment: 0.8
                    ))
            ],
            action: .supported(ActionDefinition(kind: .playPause, value: "")),
            qualification: CustomGestureQualification(state: .qualified, testedSampleCount: 3),
            revision: 2
        )
    }

    private func holdDefinition() -> CustomGestureDefinition {
        var hold = definition(name: "Hold", direction: .right, enabled: false)
        hold.stages = [CustomGestureStage(primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03))]
        return hold
    }

    /// An enabled four-finger upward swipe qualified by recognizer algorithm
    /// 1, so it waits for Test Lab to requalify it.
    private func outdatedSlideUp() -> CustomGestureDefinition {
        var slide = definition(name: "Slide Up", direction: .up, enabled: true)
        slide.qualification.algorithmVersion = 1
        return slide
    }

    /// Simulates the runtime ending an inspection session on its own.
    private func endSession(_ sessionID: UUID, runtime: MockRuntimeController) {
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        runtime.onLiveTouchSnapshot?(projector.stop(timestamp: 0.5))
    }

    private func stoppedSnapshot(_ sessionID: UUID) -> GestureLiveTouchSnapshot {
        var projector = GestureLiveTouchProjector(sessionID: sessionID)
        return projector.stop(timestamp: 1)
    }

    /// Four fingers land 30 ms apart, travel 0.1 in `direction`, then lift
    /// 17 ms apart.
    private func perform(
        swipe direction: GestureTranslationDirection,
        runtime: MockRuntimeController,
        projector: inout GestureLiveTouchProjector,
        start: TimeInterval
    ) {
        let (deltaX, deltaY) = direction == .up ? (0.0, 0.1) : (0.1, 0.0)
        for landed in 1...4 {
            deliver(runtime, &projector, frame(timestamp: start + Double(landed - 1) * 0.03, contacts: landed))
        }
        let landedAt = start + 0.09
        for step in 1...2 {
            let progress = Double(step) / 2
            deliver(
                runtime,
                &projector,
                frame(
                    timestamp: landedAt + 0.05 * Double(step),
                    contacts: 4,
                    x: 0.4 + deltaX * progress,
                    y: 0.45 + deltaY * progress
                )
            )
        }
        for remaining in stride(from: 3, through: 0, by: -1) {
            let timestamp = landedAt + 0.15 + Double(3 - remaining) * 0.017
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

    /// Polls `condition` on the main actor for up to two seconds.
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }
}

private final class RouterProbeOwner {}
