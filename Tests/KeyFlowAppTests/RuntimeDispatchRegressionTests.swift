import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

@Suite("Runtime dispatch regressions", .serialized)
@MainActor
struct RuntimeDispatchRegressionTests {
    @Test("A settings change keeps calibration running; pause interrupts it exactly once")
    func calibrationSurvivesSnapshotUpdates() async throws {
        let runtime = AppRuntimeController(syntheticMarker: 9_801)
        runtime.update(snapshot: volumeSnapshot(revision: 1))
        var volumeSteps = 0
        runtime.onContinuousVolume = { _, _ in volumeSteps += 1 }
        let session = try runtime.beginGestureCalibration(
            sessionID: UUID(),
            trial: try GestureCalibrationTrial(kind: .tap, expectedFingerCount: 4)
        )
        var interruptions = 0
        session.onInterrupted = { interruptions += 1 }

        runtime.update(snapshot: volumeSnapshot(revision: 2))
        await settle()
        runtime.receiveVerticalGesture(.verticalChanged(fingerCount: 4, deltaY: 0.3))
        #expect(runtime.gestureInputRouter.mode != .normal)
        #expect(volumeSteps == 0)
        #expect(interruptions == 0)

        runtime.setPaused(true)
        await settle()
        #expect(runtime.gestureInputRouter.mode == .normal)
        #expect(interruptions == 1)
        #expect(throws: GestureInputRoutingError.staleSession) {
            try session.measurement(timedOut: false)
        }
        session.finish()
        await settle()
        #expect(interruptions == 1)
    }

    @Test("An owner that finishes calibration is never told it was interrupted")
    func finishedCalibrationIsNotInterrupted() async throws {
        let runtime = AppRuntimeController(syntheticMarker: 9_802)
        let session = try runtime.beginGestureCalibration(
            sessionID: UUID(),
            trial: try GestureCalibrationTrial(kind: .tap, expectedFingerCount: 4)
        )
        var interruptions = 0
        session.onInterrupted = { interruptions += 1 }

        session.finish()
        runtime.setPaused(true)
        await settle()

        #expect(interruptions == 0)
    }

    @Test("Losing the touch provider interrupts calibration instead of letting it time out")
    func providerFailureInterruptsCalibration() async throws {
        let runtime = AppRuntimeController(syntheticMarker: 9_808)
        var statuses: [MultitouchProviderStatus] = []
        runtime.onMultitouchStatus = { statuses.append($0) }
        let session = try runtime.beginGestureCalibration(
            sessionID: UUID(),
            trial: try GestureCalibrationTrial(kind: .tap, expectedFingerCount: 4)
        )
        var interruptions = 0
        session.onInterrupted = { interruptions += 1 }

        runtime.receiveProviderStatus(.running)
        await settle()
        #expect(interruptions == 0)
        runtime.receiveProviderStatus(.failed(.startFailed))
        await settle()

        #expect(interruptions == 1)
        #expect(runtime.gestureInputRouter.mode == .normal)
        #expect(statuses == [.running, .failed(.startFailed)])
    }

    @Test("A settings change keeps inspection running; pause stops it")
    func inspectionSurvivesSnapshotUpdates() async throws {
        let runtime = AppRuntimeController(syntheticMarker: 9_803)
        var phases: [GestureLiveTouchPhase] = []
        runtime.onLiveTouchSnapshot = { phases.append($0.phase) }
        let sessionID = UUID()
        let session = try runtime.beginGestureInspection(
            sessionID: sessionID,
            maximumFramesPerSecond: 30
        )

        runtime.update(snapshot: volumeSnapshot(revision: 3))
        await settle()
        #expect(runtime.gestureInputRouter.mode == .inspecting(sessionID: sessionID))
        #expect(phases.isEmpty)

        runtime.setPaused(true)
        await settle()
        #expect(runtime.gestureInputRouter.mode == .normal)
        #expect(phases.last == .stopped)
        session.finish()
    }

    @Test("Every path that drops the active volume gesture reports its end")
    func volumeEndIsAlwaysReported() {
        let runtime = AppRuntimeController(syntheticMarker: 9_804)
        runtime.update(snapshot: volumeSnapshot(revision: 4))
        var ended = 0
        runtime.onContinuousVolumeEnded = { _ in ended += 1 }

        runtime.receiveVerticalGesture(.verticalChanged(fingerCount: 4, deltaY: 0.3))
        runtime.receiveVerticalGesture(.verticalCancelled)
        #expect(ended == 1)

        runtime.receiveVerticalGesture(.verticalChanged(fingerCount: 4, deltaY: 0.3))
        runtime.update(snapshot: volumeSnapshot(revision: 5))
        #expect(ended == 2)

        runtime.receiveVerticalGesture(.verticalChanged(fingerCount: 4, deltaY: 0.3))
        runtime.setPaused(true)
        #expect(ended == 3)

        runtime.setPaused(false)
        runtime.receiveVerticalGesture(.verticalCancelled)
        #expect(ended == 3)
    }

    @Test("A settings change always closes an active built-in window switcher")
    func snapshotUpdateCancelsSwitcher() {
        var settings = GestureSettings.default
        settings.interactiveWindowSwitcherEnabled = true
        let runtime = AppRuntimeController(syntheticMarker: 9_805)
        runtime.update(snapshot: RuntimeSnapshot(configuration: .init(revision: 6, gestureSettings: settings)))
        var events: [GestureRecognitionEvent] = []
        runtime.onInteractiveWindowSwitcher = { _, event in events.append(event) }

        runtime.receiveHorizontalGesture(.horizontalBegan(translationX: 0.1, translationY: 0))
        runtime.update(snapshot: RuntimeSnapshot(configuration: .init(revision: 7, gestureSettings: settings)))
        runtime.receiveHorizontalGesture(.horizontalEnded(translationX: 0.2, translationY: 0))

        #expect(events == [.horizontalBegan(translationX: 0.1, translationY: 0), .horizontalCancelled])
    }

    @Test("A continuous gesture first seen at release is never dispatched as one discrete step")
    func uncommittedContinuousGestureEnd() {
        let volume = continuousDefinition(activation: .continuousOneAxis, direction: .right, action: .volumeUp)
        let switcher = continuousDefinition(
            activation: .continuousTwoAxis,
            direction: .any,
            action: .windowSwitcher
        )
        let runtime = AppRuntimeController(syntheticMarker: 9_806)
        runtime.update(snapshot: snapshot([volume, switcher], revision: 8))
        var requests: [CustomGestureExecutionRequest] = []
        runtime.onCustomGesture = { requests.append($0) }
        let endMotion = motion(timestamp: 2, x: 0.1)

        runtime.receiveCustomGesture(update(.ended(summary(volume.id)), generation: 8, motion: endMotion))
        runtime.receiveCustomGesture(update(.ended(summary(switcher.id)), generation: 8, motion: endMotion))

        #expect(requests.map(\.phase) == [.began, .ended])
        #expect(requests.allSatisfy { $0.gestureID == volume.id })
        #expect(requests.first?.motion?.translation == .zero)
        #expect(abs((requests.last?.motion?.delta.x ?? 0) - 0.1) < 0.000_001)
    }

    @Test("A different gesture ending cancels the active continuous gesture first")
    func mismatchedEndCancelsActiveGesture() {
        let volume = continuousDefinition(activation: .continuousOneAxis, direction: .right, action: .volumeUp)
        var tap = continuousDefinition(activation: .discrete, direction: .right, action: .playPause)
        tap.displayName = "Five-Finger Tap"
        tap.stages = [CustomGestureStage(primitive: .tap(maximumMovement: 0.03), maximumDuration: 0.5)]
        let runtime = AppRuntimeController(syntheticMarker: 9_807)
        runtime.update(snapshot: snapshot([volume, tap], revision: 9))
        var requests: [CustomGestureExecutionRequest] = []
        runtime.onCustomGesture = { requests.append($0) }

        runtime.receiveCustomGesture(
            update(.committed(summary(volume.id)), generation: 9, fingerCount: 5, motion: motion(timestamp: 1, x: 0.06))
        )
        runtime.receiveCustomGesture(update(.ended(summary(tap.id)), generation: 9))

        #expect(requests.map(\.phase) == [.began, .cancelled, .discrete])
        #expect(requests.map(\.gestureID) == [volume.id, volume.id, tap.id])
        #expect(requests[1].fingerCount == 5)
    }

    @Test("The app model never executes a continuous activation or the switcher discretely")
    func appModelRejectsDiscreteContinuousRequests() async {
        let executor = DispatchMockActionExecutor()
        let model = AppModel(
            repository: InMemoryDispatchConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            actionExecutor: executor,
            runtime: MockRuntimeController(),
            windowSwitcher: DispatchMockWindowSwitcher(),
            applicationPresentation: DispatchMockApplicationPresentation()
        )
        await model.startIfNeeded()

        model.handleCustomGestureExecution(
            request(action: .windowSwitcher, activation: .continuousTwoAxis)
        )
        model.handleCustomGestureExecution(request(action: .volumeUp, activation: .continuousOneAxis))
        model.handleCustomGestureExecution(request(action: .windowSwitcher, activation: .discrete))
        model.handleCustomGestureExecution(request(action: .playPause, activation: .discrete))
        await settle()

        #expect(executor.executed.map(\.kind) == [.playPause])
        #expect(executor.continuousSteps == 0)
    }

    private func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    private func volumeSnapshot(revision: Int) -> RuntimeSnapshot {
        var settings = GestureSettings.default
        settings.volumeAdjustment = .init(isEnabled: true, trigger: .fourFinger)
        return RuntimeSnapshot(configuration: .init(revision: revision, gestureSettings: settings))
    }

    private func snapshot(_ definitions: [CustomGestureDefinition], revision: Int) -> RuntimeSnapshot {
        var settings = GestureSettings.default
        settings.customGestures = definitions
        return RuntimeSnapshot(
            configuration: KeyFlowConfiguration(revision: revision, gestureSettings: settings)
        )
    }

    private func continuousDefinition(
        activation: CustomGestureActivation,
        direction: GestureTranslationDirection,
        action: ActionKind
    ) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: "\(activation.rawValue) \(action.rawValue)",
            fingerRange: CustomGestureFingerRange(minimum: 5, maximum: 5),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: direction,
                        activationDistance: 0.05,
                        minimumDirectionalAlignment: 0.86
                    )
                )
            ],
            activation: activation,
            action: .supported(ActionDefinition(kind: action, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            revision: 1
        )
    }

    private func summary(_ id: UUID) -> GestureCandidateSummary {
        GestureCandidateSummary(
            id: id,
            displayName: "Gesture",
            status: .ended,
            progress: 1,
            specificity: 5
        )
    }

    private func update(
        _ arbitration: GestureArbitrationUpdate,
        generation: UInt64,
        fingerCount: Int = 5,
        motion: CustomGestureRuntimeMotion? = nil
    ) -> CustomGestureRuntimeUpdate {
        CustomGestureRuntimeUpdate(
            snapshotGeneration: generation,
            fingerCount: fingerCount,
            initialZone: .center,
            arbitration: arbitration,
            motion: motion
        )
    }

    private func motion(timestamp: TimeInterval, x: Double) -> CustomGestureRuntimeMotion {
        CustomGestureRuntimeMotion(
            timestamp: timestamp,
            elapsed: 0.2,
            translation: NormalizedVector(x: x, y: 0),
            delta: NormalizedVector(x: x, y: 0),
            velocity: .zero
        )
    }

    private func request(
        action: ActionKind,
        activation: CustomGestureActivation
    ) -> CustomGestureExecutionRequest {
        CustomGestureExecutionRequest(
            gestureID: UUID(),
            definitionRevision: 1,
            displayName: "Dispatch",
            fingerCount: 4,
            action: ActionDefinition(kind: action, value: ""),
            activation: activation,
            phase: .discrete
        )
    }
}

private actor InMemoryDispatchConfigurationStore: ConfigurationStoring {
    private var configuration = KeyFlowConfiguration()

    func load() async throws -> KeyFlowConfiguration { configuration }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
    }
}

@MainActor
private final class DispatchMockActionExecutor: ActionExecuting {
    var executed: [ActionDefinition] = []
    var continuousSteps = 0

    func execute(
        _ action: ActionDefinition,
        screenshotStorage _: ScreenshotStorageSettings
    ) async throws {
        executed.append(action)
    }

    func executeContinuousVolume(
        _: ActionDefinition,
        stepCount: Int,
        stepPercentage _: Int
    ) throws {
        continuousSteps += stepCount
    }
}

@MainActor
private final class DispatchMockWindowSwitcher: WindowSwitching {
    func setEnabled(_: Bool) {}
    func update(preferences _: WindowSwitcherPreferences) {}
    func update(appearance _: OverlayAppearancePreferences) {}
    func begin(translationX _: Double, translationY _: Double) throws -> WindowSwitcherSession {
        WindowSwitcherSession()
    }
    func update(_: WindowSwitcherSession, translationX _: Double, translationY _: Double) {}
    func finish(_: WindowSwitcherSession, translationX _: Double, translationY _: Double) throws -> Bool {
        false
    }
    func cancel(_: WindowSwitcherSession) {}
}

@MainActor
private final class DispatchMockApplicationPresentation: ApplicationPresentationControlling {
    var isHiddenFromDock = false
    func prepareHiddenFromDock(_: Bool) {}
    func relaunch() throws {}
}
