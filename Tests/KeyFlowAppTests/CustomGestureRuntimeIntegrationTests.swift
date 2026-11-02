import CoreGraphics
import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

@Suite("Custom gesture runtime integration", .serialized)
@MainActor
struct CustomGestureRuntimeIntegrationTests {
    @Test("Normal raw frames reach the custom engine and preserve exact lifecycle")
    func monitorIntegration() {
        let definition = enabledDefinition()
        let snapshot = runtimeSnapshot(definition: definition, revision: 7)
        let monitor = GestureMonitor()
        var updates: [CustomGestureRuntimeUpdate] = []
        monitor.onCustomGesture = { updates.append($0) }
        monitor.updateCustomGestureSnapshot(snapshot.compiledCustomGestures.snapshot)

        monitor.receive(frame(timestamp: 1, x: 0.4))
        monitor.receive(frame(timestamp: 1.1, x: 0.5))
        monitor.receive(frame(timestamp: 1.2, x: nil))

        #expect(updates.contains { $0.arbitration.committedID == definition.id })
        #expect(updates.contains { $0.arbitration.endedID == definition.id })
        #expect(updates.allSatisfy { $0.snapshotGeneration == 7 })
    }

    @Test("An explicitly enabled one-finger definition reaches normal runtime")
    func oneFingerMonitorIntegration() {
        var definition = enabledDefinition()
        definition.displayName = "One-Finger Right"
        definition.fingerRange = .init(minimum: 1, maximum: 1)
        let snapshot = runtimeSnapshot(definition: definition, revision: 71)
        let monitor = GestureMonitor()
        var updates: [CustomGestureRuntimeUpdate] = []
        monitor.onCustomGesture = { updates.append($0) }
        monitor.updateCustomGestureSnapshot(snapshot.compiledCustomGestures.snapshot)

        monitor.receive(frame(timestamp: 1, x: 0.4, count: 1))
        monitor.receive(frame(timestamp: 1.1, x: 0.5, count: 1))
        monitor.receive(frame(timestamp: 1.2, x: nil, count: 1))

        #expect(updates.contains { $0.fingerCount == 1 && $0.arbitration.committedID == definition.id })
        #expect(updates.contains { $0.fingerCount == 1 && $0.arbitration.endedID == definition.id })
    }

    @Test("A physical click cancels raw tap recognition until every contact releases")
    func physicalClickSeparation() {
        var definition = enabledDefinition()
        definition.displayName = "Tap"
        definition.stages = [
            CustomGestureStage(
                primitive: .tap(maximumMovement: 0.03),
                maximumDuration: 0.5
            )
        ]
        let snapshot = runtimeSnapshot(definition: definition, revision: 8)
        let monitor = GestureMonitor()
        var updates: [CustomGestureRuntimeUpdate] = []
        monitor.onCustomGesture = { updates.append($0) }
        monitor.updateCustomGestureSnapshot(snapshot.compiledCustomGestures.snapshot)

        monitor.receive(frame(timestamp: 1, x: 0.4))
        _ = monitor.handlePhysicalClick(fingerCount: 4, phase: .down, timestamp: 1.05)
        monitor.receive(frame(timestamp: 1.1, x: nil))

        #expect(updates.contains { $0.arbitration.isNoMatch })
        #expect(!updates.contains { $0.arbitration.endedID == definition.id })
        #expect(!updates.contains { $0.arbitration.committedID == definition.id })
    }

    @Test("A physical-click definition receives down and up exactly once")
    func physicalClickLifecycle() {
        let definition = physicalClickDefinition()
        let snapshot = runtimeSnapshot(definition: definition, revision: 9)
        let monitor = GestureMonitor()
        var updates: [CustomGestureRuntimeUpdate] = []
        monitor.onCustomGesture = { updates.append($0) }
        monitor.updateCustomGestureSnapshot(snapshot.compiledCustomGestures.snapshot)

        monitor.receive(frame(timestamp: 1, x: 0.4))
        #expect(
            monitor.handlePhysicalClick(
                fingerCount: 4,
                phase: .down,
                timestamp: 1.05
            )
        )
        #expect(
            monitor.handlePhysicalClick(
                fingerCount: 4,
                phase: .up,
                timestamp: 1.08
            )
        )
        monitor.receive(frame(timestamp: 1.1, x: nil))

        #expect(updates.filter { $0.arbitration.committedID == definition.id }.count == 1)
        #expect(updates.filter { $0.arbitration.endedID == definition.id }.count == 1)
    }

    @Test("Runtime dispatches one immutable request and blocks inspection or stale generations")
    func exactDispatchAndIsolation() throws {
        let definition = enabledDefinition()
        let runtimeSnapshot = runtimeSnapshot(definition: definition, revision: 11)
        let runtime = AppRuntimeController(syntheticMarker: 991)
        runtime.update(snapshot: runtimeSnapshot)
        var requests: [CustomGestureExecutionRequest] = []
        runtime.onCustomGesture = { requests.append($0) }
        let summary = candidateSummary(id: definition.id)

        runtime.receiveCustomGesture(update(.committed(summary), generation: 11))
        runtime.receiveCustomGesture(update(.changed(summary), generation: 11))
        runtime.receiveCustomGesture(update(.ended(summary), generation: 11))

        #expect(requests.count == 1)
        #expect(requests.first?.gestureID == definition.id)
        #expect(requests.first?.definitionRevision == definition.revision)
        #expect(requests.first?.action.kind == .playPause)

        runtime.receiveCustomGesture(update(.committed(summary), generation: 10))
        #expect(requests.count == 1)

        let inspection = try runtime.beginGestureInspection(
            sessionID: UUID(),
            maximumFramesPerSecond: 30
        )
        runtime.receiveCustomGesture(update(.committed(summary), generation: 11))
        #expect(requests.count == 1)
        inspection.finish()
    }

    @Test("Ambiguity executes nothing and a later contact lifecycle can dispatch again")
    func ambiguityAndNextLifecycle() {
        let definition = enabledDefinition()
        let runtime = AppRuntimeController(syntheticMarker: 992)
        runtime.update(snapshot: runtimeSnapshot(definition: definition, revision: 12))
        var requests: [CustomGestureExecutionRequest] = []
        runtime.onCustomGesture = { requests.append($0) }
        let summary = candidateSummary(id: definition.id)

        runtime.receiveCustomGesture(update(.ambiguous([summary]), generation: 12))
        #expect(requests.isEmpty)
        runtime.receiveCustomGesture(update(.committed(summary), generation: 12))
        runtime.receiveCustomGesture(update(.ended(summary), generation: 12))
        runtime.receiveCustomGesture(update(.committed(summary), generation: 12))

        #expect(requests.count == 2)
    }

    @Test("Continuous runtime emits one coalesced began-changed-ended lifecycle")
    func continuousLifecycle() {
        let definition = continuousDefinition()
        let runtime = AppRuntimeController(syntheticMarker: 996)
        runtime.update(snapshot: runtimeSnapshot(definition: definition, revision: 16))
        var requests: [CustomGestureExecutionRequest] = []
        runtime.onCustomGesture = { requests.append($0) }
        let summary = candidateSummary(id: definition.id)

        runtime.receiveCustomGesture(
            update(
                .committed(summary),
                generation: 16,
                motion: motion(timestamp: 1, x: 0.06)
            )
        )
        runtime.receiveCustomGesture(
            update(
                .changed(summary),
                generation: 16,
                motion: motion(timestamp: 1.005, x: 0.07)
            )
        )
        runtime.receiveCustomGesture(
            update(
                .changed(summary),
                generation: 16,
                motion: motion(timestamp: 1.02, x: 0.09)
            )
        )
        runtime.receiveCustomGesture(
            update(
                .ended(summary),
                generation: 16,
                motion: motion(timestamp: 1.021, x: 0.1)
            )
        )

        #expect(requests.map(\.phase) == [.began, .changed, .ended])
        #expect(requests.map(\.activation).allSatisfy { $0 == .continuousOneAxis })
        #expect(requests.map(\.translationDirection).allSatisfy { $0 == .right })
        #expect(abs((requests[1].motion?.delta.x ?? 0) - 0.03) < 0.000_001)
        #expect(abs((requests[2].motion?.delta.x ?? 0) - 0.01) < 0.000_001)
    }

    @Test("Raw touch frames drive the complete continuous action contract")
    func continuousRawTouchIntegration() {
        let definition = continuousDefinition()
        let snapshot = runtimeSnapshot(definition: definition, revision: 18)
        let runtime = AppRuntimeController(syntheticMarker: 998)
        let monitor = GestureMonitor()
        var phases: [CustomGestureExecutionPhase] = []
        runtime.update(snapshot: snapshot)
        runtime.onCustomGesture = { phases.append($0.phase) }
        monitor.updateCustomGestureSnapshot(snapshot.compiledCustomGestures.snapshot)
        monitor.onCustomGesture = { runtime.receiveCustomGesture($0) }

        monitor.receive(frame(timestamp: 1, x: 0.4))
        monitor.receive(frame(timestamp: 1.1, x: 0.46))
        monitor.receive(frame(timestamp: 1.2, x: 0.5))
        monitor.receive(frame(timestamp: 1.3, x: nil))

        #expect(phases == [.began, .changed, .ended])
    }

    @Test("Pausing a continuous winner emits one cancellation")
    func continuousCancellation() {
        let definition = continuousDefinition()
        let runtime = AppRuntimeController(syntheticMarker: 997)
        runtime.update(snapshot: runtimeSnapshot(definition: definition, revision: 17))
        var phases: [CustomGestureExecutionPhase] = []
        runtime.onCustomGesture = { phases.append($0.phase) }
        runtime.receiveCustomGesture(
            update(
                .committed(candidateSummary(id: definition.id)),
                generation: 17,
                motion: motion(timestamp: 2, x: 0.06)
            )
        )

        runtime.setPaused(true)
        runtime.setPaused(true)

        #expect(phases == [.began, .cancelled])
    }

    @Test("Native gesture suppression is off before commitment and narrow after commitment")
    func lateNativeSuppression() {
        let engine = KeyboardEngine(
            syntheticMarker: 993,
            onMatch: { _ in },
            onStatus: { _ in },
            onGestureClick: { _, _ in false }
        )
        engine.setGestureContactCount(4)
        guard
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
            let systemGesture = CGEventType(rawValue: 18)
        else {
            Issue.record("Could not create a system gesture event")
            return
        }

        #expect(engine.handle(type: systemGesture, event: event) != nil)
        engine.setCustomGestureSuppression(fingerCount: 4)
        #expect(engine.handle(type: systemGesture, event: event) == nil)
        engine.setGestureContactCount(5)
        #expect(engine.handle(type: systemGesture, event: event) != nil)
        engine.setCustomGestureSuppression(fingerCount: nil)
        engine.setGestureContactCount(4)
        #expect(engine.handle(type: systemGesture, event: event) != nil)
    }

    @Test("Early reservation requires one zone-bound owner and a healthy event tap")
    func qualifiedEarlyReservation() {
        var definition = enabledDefinition()
        definition.coexistence = .earlyReservation
        definition.stages[0].initialZone = .center
        let runtime = AppRuntimeController(syntheticMarker: 994)
        runtime.update(snapshot: runtimeSnapshot(definition: definition, revision: 14))
        let possible = candidateSummary(id: definition.id, status: .possible)

        runtime.receiveCustomGesture(
            update(.possible([possible]), generation: 14, initialZone: .center)
        )
        #expect(runtime.earlyReservationGestureID == nil)

        runtime.receiveKeyboardStatus(.running)
        runtime.receiveCustomGesture(
            update(.possible([possible]), generation: 14, initialZone: .center)
        )
        #expect(runtime.earlyReservationGestureID == definition.id)

        runtime.receiveCustomGesture(
            update(.possible([possible]), generation: 14, initialZone: .upperLeft)
        )
        #expect(runtime.earlyReservationGestureID == nil)

        runtime.receiveCustomGesture(
            update(.possible([possible]), generation: 14, initialZone: .center)
        )
        runtime.receiveKeyboardStatus(.permissionRequired("Input Monitoring"))
        #expect(runtime.earlyReservationGestureID == nil)
    }

    @Test("Overlapping early reservations fail open without choosing an owner")
    func ambiguousEarlyReservationFailsOpen() {
        var first = enabledDefinition()
        first.coexistence = .earlyReservation
        first.stages[0].initialZone = .center
        var second = first
        second.id = UUID()
        second.displayName = "Another Right"
        var settings = GestureSettings.default
        settings.customGestures = [first, second]
        let runtime = AppRuntimeController(syntheticMarker: 995)
        runtime.update(
            snapshot: RuntimeSnapshot(
                configuration: KeyFlowConfiguration(revision: 15, gestureSettings: settings)
            )
        )
        runtime.receiveKeyboardStatus(.running)
        let summaries = [
            candidateSummary(id: first.id, status: .possible),
            candidateSummary(id: second.id, status: .possible),
        ]

        runtime.receiveCustomGesture(
            update(.possible(summaries), generation: 15, initialZone: .center)
        )

        #expect(runtime.earlyReservationGestureID == nil)
    }

    @Test("App model executes a committed custom action asynchronously and records activity")
    func appModelExecution() async {
        let actionExecutor = CustomGestureMockActionExecutor()
        let runtime = MockRuntimeController()
        let model = AppModel(
            repository: CustomGestureRuntimeConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            actionExecutor: actionExecutor,
            runtime: runtime,
            windowSwitcher: CustomGestureMockWindowSwitcher(),
            applicationPresentation: CustomGestureMockApplicationPresentation()
        )
        await model.startIfNeeded()
        let request = CustomGestureExecutionRequest(
            gestureID: UUID(),
            definitionRevision: 2,
            displayName: "Hold Then Move",
            fingerCount: 4,
            action: ActionDefinition(kind: .playPause, value: "")
        )

        runtime.onCustomGesture?(request)
        await Task.yield()

        #expect(actionExecutor.executed == [request.action])
        #expect(model.activities.first?.mappingName == "Hold Then Move")
        #expect(model.activities.first?.trigger == "4-finger custom gesture")

        model.setPaused(true)
        runtime.onCustomGesture?(request)
        await Task.yield()
        #expect(actionExecutor.executed.count == 1)
    }

    @Test("App model streams projected custom volume movement and records once")
    func appModelContinuousVolume() async {
        let actionExecutor = CustomGestureMockActionExecutor()
        let model = AppModel(
            repository: CustomGestureRuntimeConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            actionExecutor: actionExecutor,
            runtime: MockRuntimeController(),
            windowSwitcher: CustomGestureMockWindowSwitcher(),
            applicationPresentation: CustomGestureMockApplicationPresentation()
        )
        await model.startIfNeeded()
        let id = UUID()

        model.handleCustomGestureExecution(
            executionRequest(
                id: id,
                action: .volumeUp,
                activation: .continuousOneAxis,
                phase: .began,
                direction: .right,
                motion: motion(timestamp: 1, x: 0.06)
            )
        )
        model.handleCustomGestureExecution(
            executionRequest(
                id: id,
                action: .volumeUp,
                activation: .continuousOneAxis,
                phase: .changed,
                direction: .right,
                motion: motion(timestamp: 1.02, x: 0.08, deltaX: 0.02)
            )
        )
        model.handleCustomGestureExecution(
            executionRequest(
                id: id,
                action: .volumeUp,
                activation: .continuousOneAxis,
                phase: .ended,
                direction: .right,
                motion: motion(timestamp: 1.04, x: 0.09, deltaX: 0.01)
            )
        )

        #expect(!actionExecutor.continuousActions.isEmpty)
        #expect(actionExecutor.continuousActions.allSatisfy { $0 == .volumeUp })
        #expect(actionExecutor.continuousStepCounts.reduce(0, +) > 0)
        #expect(model.activities.filter { $0.mappingName == "Continuous Gesture" }.count == 1)
    }

    @Test("App model forwards the complete custom two-axis switcher lifecycle")
    func appModelContinuousWindowSwitcher() async {
        let switcher = CustomGestureMockWindowSwitcher()
        let model = AppModel(
            repository: CustomGestureRuntimeConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            actionExecutor: CustomGestureMockActionExecutor(),
            runtime: MockRuntimeController(),
            windowSwitcher: switcher,
            applicationPresentation: CustomGestureMockApplicationPresentation()
        )
        await model.startIfNeeded()
        let id = UUID()

        model.handleCustomGestureExecution(
            executionRequest(
                id: id,
                action: .windowSwitcher,
                activation: .continuousTwoAxis,
                phase: .began,
                direction: .any,
                motion: motion(timestamp: 2, x: 0.05, y: 0.03)
            )
        )
        model.handleCustomGestureExecution(
            executionRequest(
                id: id,
                action: .windowSwitcher,
                activation: .continuousTwoAxis,
                phase: .changed,
                direction: .any,
                motion: motion(timestamp: 2.02, x: 0.1, y: -0.05)
            )
        )
        model.handleCustomGestureExecution(
            executionRequest(
                id: id,
                action: .windowSwitcher,
                activation: .continuousTwoAxis,
                phase: .ended,
                direction: .any,
                motion: motion(timestamp: 2.04, x: 0.1, y: -0.05)
            )
        )

        #expect(switcher.beginCount == 1)
        #expect(switcher.updateCount == 1)
        #expect(switcher.finishCount == 1)
        #expect(switcher.cancelCount == 0)
        #expect(model.activities.filter { $0.mappingName == "Continuous Gesture" }.count == 1)
    }

    private func update(
        _ arbitration: GestureArbitrationUpdate,
        generation: UInt64,
        initialZone: GestureSurfaceZone = .center,
        motion: CustomGestureRuntimeMotion? = nil
    ) -> CustomGestureRuntimeUpdate {
        CustomGestureRuntimeUpdate(
            snapshotGeneration: generation,
            fingerCount: 4,
            initialZone: initialZone,
            arbitration: arbitration,
            motion: motion
        )
    }

    private func candidateSummary(
        id: UUID,
        status: GesturePrimitiveStatus = .committed
    ) -> GestureCandidateSummary {
        GestureCandidateSummary(
            id: id,
            displayName: "Move Right",
            status: status,
            progress: 1,
            specificity: 5
        )
    }

    private func runtimeSnapshot(
        definition: CustomGestureDefinition,
        revision: Int
    ) -> RuntimeSnapshot {
        var settings = GestureSettings.default
        settings.customGestures = [definition]
        return RuntimeSnapshot(
            configuration: KeyFlowConfiguration(
                revision: revision,
                gestureSettings: settings
            )
        )
    }

    private func enabledDefinition() -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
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
            action: .supported(ActionDefinition(kind: .playPause, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            revision: 3
        )
    }

    private func physicalClickDefinition() -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: "Four-Finger Click",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .physicalClick(maximumMovement: 0.04),
                    maximumDuration: 0.5
                )
            ],
            action: .supported(ActionDefinition(kind: .playPause, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            revision: 1
        )
    }

    private func continuousDefinition() -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: "Continuous Right",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.05,
                        minimumDirectionalAlignment: 0.86
                    )
                )
            ],
            activation: .continuousOneAxis,
            action: .supported(ActionDefinition(kind: .volumeUp, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            revision: 1
        )
    }

    private func motion(
        timestamp: TimeInterval,
        x: Double,
        y: Double = 0,
        deltaX: Double = 0,
        deltaY: Double = 0
    ) -> CustomGestureRuntimeMotion {
        CustomGestureRuntimeMotion(
            timestamp: timestamp,
            elapsed: timestamp,
            translation: NormalizedVector(x: x, y: y),
            delta: NormalizedVector(x: deltaX, y: deltaY),
            velocity: .zero
        )
    }

    private func executionRequest(
        id: UUID,
        action: ActionKind,
        activation: CustomGestureActivation,
        phase: CustomGestureExecutionPhase,
        direction: GestureTranslationDirection,
        motion: CustomGestureRuntimeMotion
    ) -> CustomGestureExecutionRequest {
        CustomGestureExecutionRequest(
            gestureID: id,
            definitionRevision: 1,
            displayName: "Continuous Gesture",
            fingerCount: 4,
            action: ActionDefinition(kind: action, value: ""),
            activation: activation,
            phase: phase,
            motion: motion,
            translationDirection: direction
        )
    }

    private func frame(timestamp: TimeInterval, x: Double?, count: Int = 4) -> RawTouchFrame {
        RawTouchFrame(
            points: x.map { coordinate in
                (1...count).map { index in
                    RawTouchPoint(
                        identifier: Int32(index),
                        state: 4,
                        x: coordinate + Double(index) * 0.01,
                        y: 0.48 + Double(index % 2) * 0.04,
                        size: 0.5
                    )
                }
            } ?? [],
            timestamp: timestamp
        )
    }
}

private actor CustomGestureRuntimeConfigurationStore: ConfigurationStoring {
    private var configuration = KeyFlowConfiguration()

    func load() async throws -> KeyFlowConfiguration { configuration }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
    }
}

@MainActor
private final class CustomGestureMockApplicationPresentation:
    ApplicationPresentationControlling
{
    var isHiddenFromDock = false
    func prepareHiddenFromDock(_: Bool) {}
    func relaunch() throws {}
}

@MainActor
private final class CustomGestureMockWindowSwitcher: WindowSwitching {
    var beginCount = 0
    var updateCount = 0
    var finishCount = 0
    var cancelCount = 0

    func setEnabled(_: Bool) {}
    func update(preferences _: WindowSwitcherPreferences) {}
    func update(appearance _: OverlayAppearancePreferences) {}
    func begin(translationX _: Double, translationY _: Double) throws -> WindowSwitcherSession {
        beginCount += 1
        return WindowSwitcherSession()
    }
    func update(_: WindowSwitcherSession, translationX _: Double, translationY _: Double) { updateCount += 1 }
    func finish(_: WindowSwitcherSession, translationX _: Double, translationY _: Double) throws -> Bool {
        finishCount += 1
        return true
    }
    func cancel(_: WindowSwitcherSession) { cancelCount += 1 }
}

@MainActor
private final class CustomGestureMockActionExecutor: ActionExecuting {
    var executed: [ActionDefinition] = []
    var continuousActions: [ActionKind] = []
    var continuousStepCounts: [Int] = []

    func execute(
        _ action: ActionDefinition,
        screenshotStorage _: ScreenshotStorageSettings
    ) async throws {
        executed.append(action)
    }

    func executeContinuousVolume(
        _ action: ActionDefinition,
        stepCount: Int,
        stepPercentage _: Int
    ) throws {
        continuousActions.append(action.kind)
        continuousStepCounts.append(stepCount)
    }
}
