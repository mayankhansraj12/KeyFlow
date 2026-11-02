import Foundation
import KeyFlowCore

enum MultitouchProviderStatus: Equatable, Sendable {
    case starting
    case running
    case unavailable(MultitouchProviderIssue)
    case failed(MultitouchProviderIssue)
}

@MainActor
final class GestureMonitor {
    let inputRouter: GestureInputRouter
    /// Read by the event-tap thread; see `GesturePhysicalClickGate`.
    nonisolated let physicalClickGate: GesturePhysicalClickGate
    private var recognitionThresholds = GestureRecognitionThresholds.productionDefault
    var inspectionRecognizer = CustomGestureRuntimeEngine()
    var calibrationCapture: GestureCalibrationCapture?
    var liveTouchProjector: GestureLiveTouchProjector?
    private var liveTouchPublicationGate = GestureLiveTouchPublicationGate(
        maximumFramesPerSecond: 60
    )
    private var lastCalibrationPublicationTime: TimeInterval = -.infinity
    /// Provider lifecycle (sleep, wake, device changes, retries) for the runtime.
    let provider: MultitouchProviderController
    private var lastReportedContactCount = -1
    private(set) var lastExclusiveFrameTimestamp: TimeInterval?
    /// Finger count of the click-down `handlePhysicalClick` consumed last.
    var consumedClickFingerCount: Int?
    var consumedClickOutcome = ConsumedClickOutcome()
    private var contactLatch = GestureContactLatch()
    private(set) var normalCapturePolicy = RawMultitouchCapturePolicy.normal()
    private var isPaused = false
    private var normalRecognitionGeneration: UInt64 = 0

    private(set) lazy var normalRecognitionEngine = NormalGestureRecognitionEngine(
        clickGate: physicalClickGate
    ) { [weak self] result in
        let dispatch = KeyFlowPerformance.begin("MainActorDispatch", using: KeyFlowPerformance.input)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                dispatch.end()
                self?.receiveNormalRecognition(result)
            }
        }
    }

    var onGesture: ((TriggerKind) -> Void)?
    var onVerticalGesture: ((GestureRecognitionEvent) -> Void)?
    var onHorizontalGesture: ((GestureRecognitionEvent) -> Void)?
    var onCustomGesture: ((CustomGestureRuntimeUpdate) -> Void)?
    var onProviderStatus: ((MultitouchProviderStatus) -> Void)?
    var onContactCountChanged: ((Int) -> Void)?
    var onGestureContactStateChanged: ((GestureContactLatch) -> Void)?
    var onCalibrationSnapshot: ((GestureCalibrationLiveSnapshot) -> Void)?
    var onLiveTouchSnapshot: ((GestureLiveTouchSnapshot) -> Void)?
    /// A click the normal route consumed for a custom candidate that then failed
    /// without any action; the event tap may hand it back to the system.
    var onConsumedClickRejected: (() -> Void)?

    init(
        inputRouter: GestureInputRouter = GestureInputRouter(),
        makeProvider: @escaping MultitouchProviderFactory = RawMultitouchProvider.make
    ) {
        self.inputRouter = inputRouter
        physicalClickGate = GesturePhysicalClickGate(router: inputRouter)
        provider = MultitouchProviderController(makeProvider: makeProvider)
        provider.onStatus = { [weak self] status in self?.onProviderStatus?(status) }
        provider.onProviderStopped = { [weak self] in self?.resetProviderLifecycle() }
        provider.onSurfaceAspectRatioChanged = { [weak self] aspectRatio in
            self?.applySurfaceAspectRatio(aspectRatio)
        }
    }

    /// Trackpad width ÷ height used by custom-gesture geometry; square until the
    /// provider reports the device's physical dimensions.
    private(set) var surfaceAspectRatio = GestureSurfaceAspect.square

    func applySurfaceAspectRatio(_ aspectRatio: Double?) {
        let value = GestureSurfaceAspect.bounded(aspectRatio ?? GestureSurfaceAspect.square)
        surfaceAspectRatio = value
        normalRecognitionEngine.updateSurfaceAspectRatio(value)
        inspectionRecognizer.surfaceAspectRatio = value
    }

    func start() {
        guard !provider.isRunning else { return }
        inspectionRecognizer.reset()
        normalRecognitionGeneration = normalRecognitionEngine.reset()

        let inputRouter = inputRouter
        let normalRecognitionEngine = normalRecognitionEngine
        provider.start { [weak self] frame in
            if inputRouter.mode == .normal {
                normalRecognitionEngine.enqueue(frame)
            } else {
                // Exclusive tools publish bounded, non-executing UI feedback.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.receiveExclusiveFrame(frame)
                    }
                }
            }
        }
    }

    func stop() {
        provider.stop()
    }

    private func resetProviderLifecycle() {
        cancelGestureIfNeeded()
        consumedClickOutcome.reset()
        reportContactCount(0)
        updateGestureContactState(contactCount: 0)
        finishLiveTouchIfNeeded()
        normalRecognitionGeneration = normalRecognitionEngine.reset()
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        provider.setCapturePaused(paused)
        normalRecognitionGeneration = normalRecognitionEngine.setPaused(
            paused,
            lockUntilRelease: lastReportedContactCount > 0
        )
        if paused {
            reportContactCount(0)
            suspendContactLatchUntilRelease()
            finishLiveTouchIfNeeded()
        }
    }

    func updateVolumePreferences(_ preferences: VolumeAdjustmentPreferences) {
        normalRecognitionEngine.updateVolumePreferences(preferences)
    }

    func normalRecognitionMetrics() -> NormalGestureRecognitionMetrics {
        normalRecognitionEngine.metricsSnapshot()
    }

    func updateRecognitionThresholds(_ thresholds: GestureRecognitionThresholds) {
        guard thresholds != recognitionThresholds else { return }
        recognitionThresholds = thresholds
        let result = normalRecognitionEngine.updateThresholds(
            thresholds,
            lockUntilRelease: lastReportedContactCount > 0,
            contactCount: max(lastReportedContactCount, 0)
        )
        normalRecognitionGeneration = result.generation
        receiveNormalRecognition(result)
        abandonNormalContactLifecycle()
    }

    /// `fixedGestureTriggers` are the built-in triggers that have a mapping; a
    /// fixed event for one of them owns its physical gesture over custom ones.
    func updateCustomGestureSnapshot(
        _ snapshot: CompiledGestureSnapshot,
        fixedGestureContactCounts: Set<Int> = [3, 4, 5],
        fixedGestureTriggers: Set<TriggerKind> = [],
        continuousConsumers: ContinuousGestureConsumers = .all
    ) {
        let result = normalRecognitionEngine.updateSnapshot(
            snapshot,
            fixedGestureContactCounts: fixedGestureContactCounts,
            fixedGestureTriggers: fixedGestureTriggers,
            continuousConsumers: continuousConsumers,
            lockUntilRelease: lastReportedContactCount > 0,
            contactCount: max(lastReportedContactCount, 0)
        )
        normalRecognitionGeneration = result.generation
        receiveNormalRecognition(result)
        abandonNormalContactLifecycle()
        _ = inspectionRecognizer.replaceSnapshot(snapshot)
        normalCapturePolicy = .normal(
            snapshot: snapshot,
            fixedGestureContactCounts: fixedGestureContactCounts,
            fixedGestureTriggers: fixedGestureTriggers
        )
        if inputRouter.mode == .normal {
            provider.updateCapturePolicy(normalCapturePolicy)
        }
    }

    func beginLiveTouch(sessionID: UUID, maximumFramesPerSecond: Int) throws {
        guard inputRouter.mode == .inspecting(sessionID: sessionID) else {
            throw GestureInputRoutingError.staleSession
        }
        normalRecognitionGeneration = normalRecognitionEngine.reset(
            lockUntilRelease: lastReportedContactCount > 0
        )
        inspectionRecognizer.reset()
        calibrationCapture?.cancel()
        calibrationCapture = nil
        liveTouchProjector = GestureLiveTouchProjector(
            sessionID: sessionID,
            surfaceAspectRatio: surfaceAspectRatio
        )
        liveTouchPublicationGate = GestureLiveTouchPublicationGate(
            maximumFramesPerSecond: maximumFramesPerSecond
        )
        provider.updateCapturePolicy(.inspection)
        updateGestureContactState(contactCount: 0)
    }

    func finishLiveTouch(sessionID: UUID) {
        guard liveTouchProjector?.sessionID == sessionID else { return }
        if var projector = liveTouchProjector {
            let snapshot = projector.stop()
            onLiveTouchSnapshot?(snapshot)
        }
        liveTouchProjector = nil
        liveTouchPublicationGate.reset()
        normalRecognitionGeneration = normalRecognitionEngine.reset(
            lockUntilRelease: lastReportedContactCount > 0
        )
        provider.updateCapturePolicy(normalCapturePolicy)
        inspectionRecognizer.reset()
        reportContactCount(0)
        suspendContactLatchUntilRelease()
    }

    func beginCalibrationTrial(sessionID: UUID, trial: GestureCalibrationTrial) throws {
        guard
            inputRouter.mode
                == .calibrating(
                    sessionID: sessionID,
                    trialID: trial.id,
                    trialKind: trial.kind,
                    expectedFingerCount: trial.expectedFingerCount
                )
        else { throw GestureInputRoutingError.staleSession }
        normalRecognitionGeneration = normalRecognitionEngine.reset(
            lockUntilRelease: lastReportedContactCount > 0
        )
        calibrationCapture?.cancel()
        calibrationCapture = GestureCalibrationCapture(
            sessionID: sessionID,
            trial: trial,
            initialContactCount: max(lastReportedContactCount, 0)
        )
        provider.updateCapturePolicy(.calibration)
        lastCalibrationPublicationTime = -.infinity
    }

    func calibrationMeasurement(
        sessionID: UUID,
        timedOut: Bool = false
    ) throws -> GestureCalibrationMeasurement {
        guard let calibrationCapture, calibrationCapture.sessionID == sessionID else {
            throw GestureInputRoutingError.staleSession
        }
        return try calibrationCapture.measurement(timedOut: timedOut)
    }

    func finishCalibration(sessionID: UUID) {
        guard calibrationCapture?.sessionID == sessionID else { return }
        calibrationCapture?.cancel()
        calibrationCapture = nil
        normalRecognitionGeneration = normalRecognitionEngine.reset(
            lockUntilRelease: lastReportedContactCount > 0
        )
        provider.updateCapturePolicy(normalCapturePolicy)
        reportContactCount(0)
        suspendContactLatchUntilRelease()
    }

    /// Entry point for frames the provider handed to the main actor while an
    /// exclusive tool owned input. Frames that arrive after the route ended
    /// are dropped rather than replayed out of order into normal recognition;
    /// a release still ends the route's contact lifecycle so the normal
    /// release barrier does not wait for a release that already happened.
    func receiveExclusiveFrame(_ frame: RawTouchFrame) {
        guard inputRouter.mode == .normal else {
            receive(frame)
            return
        }
        guard frame.points.isEmpty else { return }
        if normalRecognitionEngine.acknowledgeRouteRelease() {
            reportContactCount(0)
            updateGestureContactState(contactCount: 0)
        }
    }

    func receive(_ frame: RawTouchFrame) {
        if inputRouter.mode == .normal {
            receiveNormalRecognition(normalRecognitionEngine.processSynchronously(frame))
            return
        }
        physicalClickGate.observeFrame(timestamp: frame.timestamp)
        lastExclusiveFrameTimestamp = frame.timestamp
        if isPaused {
            if frame.points.isEmpty {
                reportContactCount(0)
                updateGestureContactState(contactCount: 0)
            }
            return
        }
        // RawMultitouchProvider has already removed proximity and lingering contacts.
        // Avoid allocating another filtered array for every display-rate frame.
        let points = frame.points
        reportContactCount(points.count)

        switch inputRouter.mode {
        case let .inspecting(sessionID):
            updateGestureContactState(contactCount: points.count)
            guard var projector = liveTouchProjector,
                projector.sessionID == sessionID
            else { return }
            let recognition = inspectionRecognizer.process(
                points: touchSamples(from: points),
                timestamp: frame.timestamp
            )
            let snapshot = projector.project(frame, recognition: recognition)
            liveTouchProjector = projector
            if liveTouchPublicationGate.shouldPublish(snapshot) {
                onLiveTouchSnapshot?(snapshot)
            }
            return

        case let .calibrating(
            sessionID,
            trialID,
            trialKind,
            expectedFingerCount
        ):
            updateGestureContactState(contactCount: points.count)
            guard let calibrationCapture,
                calibrationCapture.sessionID == sessionID,
                calibrationCapture.trial.id == trialID,
                calibrationCapture.trial.kind == trialKind,
                calibrationCapture.trial.expectedFingerCount == expectedFingerCount
            else { return }
            let samples = touchSamples(from: points)
            let snapshot = calibrationCapture.receive(samples: samples, timestamp: frame.timestamp)
            let shouldPublish =
                snapshot.didRelease
                || frame.timestamp - lastCalibrationPublicationTime >= (1.0 / 30.0)
            if shouldPublish {
                lastCalibrationPublicationTime = frame.timestamp
                onCalibrationSnapshot?(snapshot)
            }
            return

        case .normal:
            return
        }
    }

    private func touchSamples(from points: [RawTouchPoint]) -> [TouchSample] {
        points.map {
            TouchSample(identifier: $0.identifier, x: Double($0.x), y: Double($0.y))
        }
    }

    private func finishLiveTouchIfNeeded() {
        guard let sessionID = liveTouchProjector?.sessionID else { return }
        finishLiveTouch(sessionID: sessionID)
    }

    private func reportContactCount(_ count: Int) {
        guard count != lastReportedContactCount else { return }
        lastReportedContactCount = count
        onContactCountChanged?(count)
    }

    private func updateGestureContactState(contactCount: Int) {
        let previous = contactLatch
        _ = contactLatch.update(contactCount: contactCount)
        if contactLatch != previous { onGestureContactStateChanged?(contactLatch) }
    }

    private func suspendContactLatchUntilRelease() {
        let previous = contactLatch
        contactLatch.suspendUntilRelease()
        if contactLatch != previous { onGestureContactStateChanged?(contactLatch) }
    }

    /// A generation bump while contacts are down locks normal recognition
    /// until release, so the event tap stops classifying that lifecycle too.
    private func abandonNormalContactLifecycle() {
        consumedClickOutcome.reset()
        guard inputRouter.mode == .normal else { return }
        suspendContactLatchUntilRelease()
    }

    private func cancelGestureIfNeeded() {
        let result = normalRecognitionEngine.cancel()
        normalRecognitionGeneration = result.generation
        receiveNormalRecognition(result)
    }

    /// `consumedClickDown` marks the result of a click-down the event tap consumed.
    func receiveNormalRecognition(_ result: NormalGestureRecognitionResult, consumedClickDown: Bool = false) {
        guard inputRouter.mode == .normal else { return }
        guard result.generation == normalRecognitionGeneration else {
            receiveStaleNormalRecognition(result)
            return
        }
        reportContactCount(result.contactCount)
        updateGestureContactState(contactCount: result.contactCount)
        if let update = result.customUpdate { onCustomGesture?(update) }
        for event in result.fixedEvents { route(event) }
        if consumedClickOutcome.observe(result, consumedClickDown: consumedClickDown) { onConsumedClickRejected?() }
    }

    /// A generation bump must not strand state that only this result would
    /// clear. Releases and terminal events from an older generation still
    /// apply, as cancellations; nothing that starts or advances an action does.
    private func receiveStaleNormalRecognition(_ result: NormalGestureRecognitionResult) {
        if result.contactCount == 0 {
            reportContactCount(0)
            updateGestureContactState(contactCount: 0)
        }
        if let update = result.customUpdate, let cancellation = update.terminalCancellation {
            onCustomGesture?(cancellation)
        }
        for event in result.fixedEvents {
            switch event {
            case .horizontalEnded, .horizontalCancelled: route(.horizontalCancelled)
            case .verticalEnded, .verticalCancelled: route(event)
            case .discrete, .verticalChanged, .horizontalBegan, .horizontalChanged: break
            }
        }
    }

    private func route(_ event: GestureRecognitionEvent) {
        switch event {
        case let .discrete(gesture):
            onGesture?(gesture)
        case .verticalChanged, .verticalEnded, .verticalCancelled:
            onVerticalGesture?(event)
        case .horizontalBegan, .horizontalChanged, .horizontalEnded, .horizontalCancelled:
            onHorizontalGesture?(event)
        }
    }
}
