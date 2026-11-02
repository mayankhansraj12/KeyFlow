import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Gesture Studio input lifecycle regressions", .serialized)
@MainActor
struct GestureStudioRegressionTests {
    // MARK: Click capture and window activity (ST-1)

    @Test("Live Touch never asks the runtime to consume a physical click")
    func liveTouchNeverCapturesClicks() async throws {
        let (appModel, runtime) = await makeAppModel()
        let studio = GestureStudioModel(appModel: appModel)
        studio.start(maximumFramesPerSecond: 60)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))

        swipe(runtime: runtime, projector: &projector, start: 1, deltaX: 0.1)

        #expect(studio.isInspecting)
        #expect(runtime.inspectionClickCaptures.isEmpty)
        studio.stop()
        #expect(runtime.inspectionFinishCount == 1)
    }

    @Test("The Creator captures clicks only while an example that may be a click is armed")
    func creatorCapturesClicksOnlyWhileArmed() async throws {
        let (appModel, runtime) = await makeAppModel()
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        #expect(runtime.inspectionClickCaptures.isEmpty)

        creator.begin()
        #expect(runtime.inspectionClickCaptures == [4])
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))
        swipe(runtime: runtime, projector: &projector, start: 1, deltaX: 0.1)
        #expect(creator.positiveExamples.count == 1)
        #expect(runtime.inspectionClickCaptures == [4, nil])

        creator.armNextExample()
        #expect(creator.isArmed)
        #expect(runtime.inspectionClickCaptures == [4, nil])
        creator.stop()
    }

    @Test("Test Lab captures clicks only while a click gesture's test is armed")
    func testLabCapturesClicksForClickGesture() async throws {
        let definition = definition(name: "Four-Finger Click", primitive: .physicalClick(maximumMovement: 0.05))
        let (appModel, runtime) = await makeAppModel(definitions: [definition])
        let test = SavedGestureTestModel(appModel: appModel, definitionID: definition.id)
        test.start(maximumFramesPerSecond: 60)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))
        #expect(runtime.inspectionClickCaptures.isEmpty)

        test.arm(.shouldMatch)
        #expect(runtime.inspectionClickCaptures == [4])
        land(runtime: runtime, projector: &projector, start: 1)
        for phase in [GesturePhysicalClickPhase.down, .up] {
            let click = projector.projectPhysicalClick(phase: phase, recognition: nil, timestamp: 1.2)
            runtime.onLiveTouchSnapshot?(try #require(click))
        }
        lift(runtime: runtime, projector: &projector, start: 1.3)

        #expect(test.attempts.last?.passed == true)
        #expect(runtime.inspectionClickCaptures == [4, nil])
        test.stop()
    }

    @Test("A background Studio window releases input and resumes when it returns")
    func backgroundWindowReleasesInput() async throws {
        let (appModel, runtime) = await makeAppModel()
        let studio = GestureStudioModel(appModel: appModel)
        let creator = GestureCreatorModel(appModel: appModel)
        studio.start(maximumFramesPerSecond: 60)
        let firstSession = try #require(runtime.lastInspectionSessionID)

        studio.setWindowActive(false)
        #expect(!studio.isInspecting)
        #expect(runtime.inspectionFinishCount == 1)
        studio.setWindowActive(true)
        #expect(studio.isInspecting)
        #expect(runtime.lastInspectionSessionID != firstSession)
        studio.stop()

        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        #expect(creator.isArmed)
        creator.setWindowActive(false)
        #expect(!creator.isArmed)
        #expect(!creator.isInspecting)
        #expect(runtime.inspectionClickCaptures.last == .some(nil))
        #expect(creator.touchInputStatusTitle == "Touch input paused")
        creator.setWindowActive(true)
        #expect(creator.isInspecting)
        creator.stop()
    }

    // MARK: Staggered landing (ST-2)

    @Test("Test Lab judges a staggered landing at the gesture's full finger count")
    func testLabStaggeredLanding() async throws {
        let definition = definition(name: "Swipe Right", primitive: rightSwipe)
        let (appModel, runtime) = await makeAppModel(definitions: [definition])
        let test = SavedGestureTestModel(appModel: appModel, definitionID: definition.id)
        test.start(maximumFramesPerSecond: 60)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))

        test.arm(.shouldMatch)
        swipe(runtime: runtime, projector: &projector, start: 1, deltaX: 0.1)
        test.arm(.shouldNotMatch)
        swipe(runtime: runtime, projector: &projector, start: 2, contacts: 3, deltaX: -0.1)

        #expect(test.attempts.count == 1)
        #expect(test.attempts.first?.passed == true)
        #expect(test.statusMessage.contains("Not evaluated"))
        #expect(!test.isArmed)
        test.stop()
    }

    @Test("Sequence qualification judges staggered landings at the full finger count")
    func compoundStaggeredLanding() async throws {
        let hold = definition(name: "Hold", primitive: .hold(minimumDuration: 0.2, maximumMovement: 0.03))
        let move = definition(
            name: "Move Right",
            primitive: .translation(
                direction: .right,
                activationDistance: 0.06,
                minimumDirectionalAlignment: 0.86
            ))
        let (appModel, runtime) = await makeAppModel(definitions: [hold, move], enabled: false)
        let builder = CompoundGestureBuilderModel(appModel: appModel)
        builder.selectSource(hold.id, at: 0)
        builder.selectSource(move.id, at: 1)
        builder.compose()
        builder.start(maximumFramesPerSecond: 60)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))

        for attempt in 0..<5 {
            builder.armNextTest()
            let start = Double(attempt + 1) * 2
            land(runtime: runtime, projector: &projector, start: start)
            deliver(runtime, &projector, frame(timestamp: start + 0.35, contacts: 4))
            deliver(runtime, &projector, frame(timestamp: start + 0.45, contacts: 4, x: 0.5))
            lift(runtime: runtime, projector: &projector, start: start + 0.55, x: 0.5)
        }

        #expect(builder.positivePassCount == 5)
        #expect(builder.stage == .qualifying)
        builder.stop()
    }

    // MARK: Interruptions and drafts (ST-17, ST-18)

    @Test("A save message survives the runtime restarting input, which reconnects by itself")
    func saveMessageSurvivesInterruption() async throws {
        let (appModel, runtime) = await makeAppModel(definitions: [])
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        let firstSession = try #require(runtime.lastInspectionSessionID)
        var projector = GestureLiveTouchProjector(sessionID: firstSession)
        creator.stage = .qualified
        creator.qualifiedDefinition = definition(name: "Swipe Right", primitive: rightSwipe)
        creator.selectActionKind(.playPause)
        await creator.saveQualifiedDefinition(enabled: true)
        let savedMessage = creator.statusMessage
        #expect(creator.stage == .saved)

        runtime.onLiveTouchSnapshot?(projector.stop(timestamp: 5))

        #expect(creator.statusMessage == savedMessage)
        #expect(!creator.isInspecting)
        await creator.inspection.pendingResume?.value
        #expect(creator.isInspecting)
        #expect(runtime.lastInspectionSessionID != firstSession)
        #expect(creator.statusMessage == savedMessage)
        creator.stop()
    }

    @Test("Switching tabs or Reduce Motion keeps an unsaved draft")
    func tabSwitchKeepsDraft() async throws {
        let (appModel, runtime) = await makeAppModel()
        let creator = GestureCreatorModel(appModel: appModel)
        creator.start(maximumFramesPerSecond: 60)
        creator.begin()
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))
        swipe(runtime: runtime, projector: &projector, start: 1, deltaX: 0.1)
        #expect(creator.positiveExamples.count == 1)

        creator.suspendInspection()
        #expect(runtime.inspectionFinishCount == 1)
        #expect(creator.positiveExamples.count == 1)
        creator.start(maximumFramesPerSecond: 60)
        #expect(creator.isInspecting)
        creator.start(maximumFramesPerSecond: 30)
        #expect(runtime.inspectionFinishCount == 2)
        #expect(creator.isInspecting)
        #expect(creator.positiveExamples.count == 1)
        #expect(creator.inferredPattern?.intent == .translation(.right))

        creator.stop()
        #expect(creator.positiveExamples.isEmpty)
    }

    @Test("Stopping one Studio screen never detaches another screen's snapshots")
    func handlerOwnershipIsPerSession() async throws {
        let (appModel, runtime) = await makeAppModel()
        let studio = GestureStudioModel(appModel: appModel)
        let creator = GestureCreatorModel(appModel: appModel)
        studio.start(maximumFramesPerSecond: 60)
        creator.start(maximumFramesPerSecond: 60)
        var projector = GestureLiveTouchProjector(sessionID: try #require(runtime.lastInspectionSessionID))

        studio.stop()
        deliver(runtime, &projector, frame(timestamp: 1, contacts: 2))

        #expect(creator.snapshot?.contacts.count == 2)
        #expect(studio.snapshot == nil)
        creator.stop()
    }

    // MARK: Fixtures

    private var rightSwipe: CustomGesturePrimitive {
        .translation(direction: .right, activationDistance: 0.04, minimumDirectionalAlignment: 0.8)
    }

    private func makeAppModel(
        definitions: [CustomGestureDefinition] = [],
        enabled: Bool = true
    ) async -> (AppModel, MockRuntimeController) {
        var settings = GestureSettings.default
        settings.customGestures = definitions.map {
            var definition = $0
            definition.isEnabled = enabled
            return definition
        }
        let runtime = MockRuntimeController()
        let appModel = AppModel(
            repository: StudioRegressionStore(
                configuration: KeyFlowConfiguration(revision: 2, gestureSettings: settings)
            ),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        await appModel.startIfNeeded()
        runtime.onMultitouchStatus?(.running)
        return (appModel, runtime)
    }

    private func definition(name: String, primitive: CustomGesturePrimitive) -> CustomGestureDefinition {
        CustomGestureDefinition(
            displayName: name,
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: primitive)],
            action: .supported(ActionDefinition(kind: .playPause, value: "")),
            qualification: CustomGestureQualification(state: .qualified, testedSampleCount: 3)
        )
    }

    /// Fingers land one at a time 30 ms apart, as they do naturally.
    private func land(
        runtime: MockRuntimeController,
        projector: inout GestureLiveTouchProjector,
        start: TimeInterval,
        contacts: Int = 4
    ) {
        for landed in 1...contacts {
            deliver(runtime, &projector, frame(timestamp: start + Double(landed - 1) * 0.03, contacts: landed))
        }
    }

    /// Fingers lift one at a time 17 ms apart, then the release frame.
    private func lift(
        runtime: MockRuntimeController,
        projector: inout GestureLiveTouchProjector,
        start: TimeInterval,
        contacts: Int = 4,
        x: Double = 0.4
    ) {
        for remaining in stride(from: contacts - 1, through: 0, by: -1) {
            let elapsed = Double(contacts - 1 - remaining) * 0.017
            deliver(runtime, &projector, frame(timestamp: start + elapsed, contacts: remaining, x: x))
        }
    }

    private func swipe(
        runtime: MockRuntimeController,
        projector: inout GestureLiveTouchProjector,
        start: TimeInterval,
        contacts: Int = 4,
        deltaX: Double
    ) {
        land(runtime: runtime, projector: &projector, start: start, contacts: contacts)
        let landed = start + Double(contacts - 1) * 0.03
        deliver(runtime, &projector, frame(timestamp: landed + 0.05, contacts: contacts, x: 0.4 + deltaX / 2))
        deliver(runtime, &projector, frame(timestamp: landed + 0.1, contacts: contacts, x: 0.4 + deltaX))
        lift(runtime: runtime, projector: &projector, start: landed + 0.15, contacts: contacts, x: 0.4 + deltaX)
    }

    private func deliver(
        _ runtime: MockRuntimeController,
        _ projector: inout GestureLiveTouchProjector,
        _ frame: RawTouchFrame
    ) {
        runtime.onLiveTouchSnapshot?(projector.project(frame))
    }

    private func frame(timestamp: TimeInterval, contacts: Int, x: Double = 0.4) -> RawTouchFrame {
        RawTouchFrame(
            points: (0..<contacts).map { offset in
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

private actor StudioRegressionStore: ConfigurationStoring {
    private var configuration: KeyFlowConfiguration

    init(configuration: KeyFlowConfiguration) {
        self.configuration = configuration
    }

    func load() async throws -> KeyFlowConfiguration { configuration }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
    }
}
