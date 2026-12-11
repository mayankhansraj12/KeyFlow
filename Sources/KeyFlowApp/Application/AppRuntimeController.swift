import Foundation
import KeyFlowCore

@MainActor
protocol RuntimeControlling: InputRecoveryControlling {
    var normalGestureRecognitionMetrics: NormalGestureRecognitionMetrics { get }
    var onMapping: ((Mapping) -> Void)? { get set }
    var onKeyboardStatus: ((KeyboardEngineStatus) -> Void)? { get set }
    var onMultitouchStatus: ((MultitouchProviderStatus) -> Void)? { get set }
    var onContactCountChanged: ((Int) -> Void)? { get set }
    var onContinuousVolume: ((Mapping, Int) -> Void)? { get set }
    var onContinuousVolumeEnded: ((Mapping) -> Void)? { get set }
    var onInteractiveWindowSwitcher: ((Mapping, GestureRecognitionEvent) -> Void)? { get set }
    var onCustomGesture: ((CustomGestureExecutionRequest) -> Void)? { get set }
    var onCalibrationSnapshot: ((GestureCalibrationLiveSnapshot) -> Void)? { get set }
    var onLiveTouchSnapshot: ((GestureLiveTouchSnapshot) -> Void)? { get set }

    func start()
    func stop()
    func update(snapshot: RuntimeSnapshot)
    func setPaused(_ paused: Bool)
    func beginGestureCalibration(
        sessionID: UUID,
        trial: GestureCalibrationTrial
    ) throws -> any GestureCalibrationSessionControlling
    func beginGestureInspection(
        sessionID: UUID,
        maximumFramesPerSecond: Int
    ) throws -> any GestureInspectionSessionControlling
    /// Forgets held chords and click pairings that macOS may never finish,
    /// for example when Secure Input hides the key releases.
    func resetTransientInput()
    /// Called on the main actor when five Escapes ask KeyFlow to pause.
    func setEmergencyPauseHandler(_ handler: @escaping @MainActor () -> Void)
    /// Times macOS disabled the keyboard event tap this session.
    var keyboardTapResetCount: Int { get }
    /// Tells the runtime which app is frontmost, for per-app rules and suspension.
    func setFrontmostApplication(_ bundleIdentifier: String?)
}

extension RuntimeControlling {
    func resetTransientInput() {}
    func setEmergencyPauseHandler(_: @escaping @MainActor () -> Void) {}
    var keyboardTapResetCount: Int { 0 }
    func setFrontmostApplication(_: String?) {}
}

@MainActor
final class AppRuntimeController: RuntimeControlling {
    var normalGestureRecognitionMetrics: NormalGestureRecognitionMetrics {
        gestureMonitor.normalRecognitionMetrics()
    }
    var onMapping: ((Mapping) -> Void)?
    var onKeyboardStatus: ((KeyboardEngineStatus) -> Void)?
    var onMultitouchStatus: ((MultitouchProviderStatus) -> Void)?
    var onContactCountChanged: ((Int) -> Void)?
    var onContinuousVolume: ((Mapping, Int) -> Void)?
    var onContinuousVolumeEnded: ((Mapping) -> Void)?
    var onInteractiveWindowSwitcher: ((Mapping, GestureRecognitionEvent) -> Void)?
    var onCustomGesture: ((CustomGestureExecutionRequest) -> Void)?
    var onCalibrationSnapshot: ((GestureCalibrationLiveSnapshot) -> Void)?
    var onLiveTouchSnapshot: ((GestureLiveTouchSnapshot) -> Void)?

    /// The click callbacks run on the event-tap thread. They decide from the
    /// lock-protected click gate and hand the phase to the main actor
    /// asynchronously, so a busy main thread can never stall system clicks.
    lazy var keyboardEngine: KeyboardEngine = {
        let gate = self.gestureMonitor.physicalClickGate
        let router = gestureInputRouter
        return KeyboardEngine(
            syntheticMarker: syntheticMarker,
            onMatch: { [weak self] mapping in
                Task { @MainActor in self?.onMapping?(mapping) }
            },
            onStatus: { [weak self] status in
                Task { @MainActor in self?.receiveKeyboardStatus(status) }
            },
            onGestureClick: { [weak self] fingerCount, phase in
                let decision = KeyFlowPerformance.begin("ClickDecision", using: KeyFlowPerformance.input)
                defer { decision.end() }
                let route = router.mode
                let consumes =
                    phase != .down || gate.consumesClick(fingerCount: fingerCount, route: route)
                let click = GesturePhysicalClick(
                    fingerCount: fingerCount,
                    phase: phase,
                    consumesNativeClick: consumes,
                    route: route,
                    timestamp: gate.frameTimestamp()
                )
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.gestureMonitor.receivePhysicalClick(click) }
                }
                return consumes
            },
            onCalibrationClick: { [weak self] event in
                guard event.phase == .up || gate.consumesCalibrationClick(event) else {
                    return false
                }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        _ = self?.gestureMonitor.handleCalibrationPhysicalClick(event)
                    }
                }
                return true
            },
            allowsFixedClickMappings: { router.mode == .normal }
        )
    }()

    lazy var gestureMonitor: GestureMonitor = {
        let monitor = GestureMonitor(inputRouter: gestureInputRouter)
        monitor.onGesture = { [weak self] kind in self?.receiveGesture(kind) }
        monitor.onVerticalGesture = { [weak self] event in self?.receiveVerticalGesture(event) }
        monitor.onHorizontalGesture = { [weak self] event in self?.receiveHorizontalGesture(event) }
        monitor.onCustomGesture = { [weak self] update in self?.receiveCustomGesture(update) }
        monitor.onProviderStatus = { [weak self] status in self?.receiveProviderStatus(status) }
        monitor.onContactCountChanged = { [weak self] count in self?.onContactCountChanged?(count) }
        monitor.onGestureContactStateChanged = { [weak self] latch in
            self?.keyboardEngine.setGestureContactLatch(latch)
        }
        monitor.onConsumedClickRejected = { [weak self] in
            self?.keyboardEngine.redeliverRejectedGestureClick()
        }
        monitor.onCalibrationSnapshot = { [weak self] snapshot in
            self?.onCalibrationSnapshot?(snapshot)
        }
        monitor.onLiveTouchSnapshot = { [weak self] snapshot in
            self?.onLiveTouchSnapshot?(snapshot)
        }
        return monitor
    }()

    private let syntheticMarker: Int64
    let gestureInputRouter = GestureInputRouter()
    var snapshot = RuntimeSnapshot(configuration: .init())
    var paused = false
    private var activeWindowSwitcherMapping: Mapping?
    private var activeVolumeMapping: Mapping?
    var activeCustomGestureID: UUID?
    var dispatchedCustomGestureID: UUID?
    var activeCustomGestureFingerCount: Int?
    var lastCustomGestureMotion: CustomGestureRuntimeMotion?
    var customGestureMotionCoalescer = CustomGestureMotionCoalescer()
    var earlyReservationGestureID: UUID?
    var earlyReservationOwners: [EarlyReservationOwner] = []
    var keyboardEventTapHealthy = false
    private var volumeGestureAccumulator = VerticalVolumeAccumulator()

    init(syntheticMarker: Int64) {
        self.syntheticMarker = syntheticMarker
    }

    func start() {
        keyboardEngine.start()
        gestureMonitor.start()
    }

    func stop() {
        gestureInputRouter.cancelActiveRoute()
        cancelActiveContinuousGestures()
        keyboardEngine.stop()
        gestureMonitor.stop()
    }

    /// Exclusive calibration and inspection routes keep running: the new
    /// snapshot is installed for normal mode and takes effect when they end.
    /// Every in-flight normal-mode gesture ends here, because the bump below
    /// abandons its lifecycle and nothing would otherwise close it.
    func update(snapshot: RuntimeSnapshot) {
        cancelActiveContinuousGestures()
        let fixedGestureContactCounts = Set(
            GestureFrame.supportedContactCounts.filter(snapshot.hasGestureMapping(fingerCount:))
        )
        gestureMonitor.updateCustomGestureSnapshot(
            snapshot.compiledCustomGestures.snapshot,
            fixedGestureContactCounts: fixedGestureContactCounts,
            fixedGestureTriggers: Set(snapshot.gestureMappings.keys),
            continuousConsumers: ContinuousGestureConsumers(mappedTriggers: snapshot.gestureMappings.keys)
        )
        self.snapshot = snapshot
        rebuildEarlyReservationOwners()
        gestureMonitor.updateVolumePreferences(snapshot.volumePreferences)
        gestureMonitor.updateRecognitionThresholds(snapshot.gestureRecognitionThresholds)
        keyboardEngine.update(snapshot: snapshot)
        gestureMonitor.setPaused(paused || keyboardEngine.isSuspendedHere)
    }

    func resetTransientInput() {
        keyboardEngine.resetTransientState()
    }

    var keyboardTapResetCount: Int { keyboardEngine.tapResetCount }

    func setEmergencyPauseHandler(_ handler: @escaping @MainActor () -> Void) {
        keyboardEngine.setEmergencyPauseHandler {
            Task { @MainActor in handler() }
        }
    }

    func setPaused(_ paused: Bool) {
        self.paused = paused
        if paused {
            gestureInputRouter.cancelActiveRoute()
            cancelActiveContinuousGestures()
        }
        keyboardEngine.setPaused(paused)
        gestureMonitor.setPaused(paused || keyboardEngine.isSuspendedHere)
    }

    func receiveGesture(_ kind: TriggerKind) {
        guard !paused, gestureInputRouter.mode == .normal else { return }
        if let mapping = snapshot.matchGesture(kind) {
            onMapping?(mapping)
        }
    }

    func receiveVerticalGesture(_ event: GestureRecognitionEvent) {
        guard !paused, gestureInputRouter.mode == .normal else { return }
        if event == .verticalEnded || event == .verticalCancelled {
            endActiveVolumeGesture()
            return
        }
        for adjustment in volumeGestureAccumulator.process(
            event,
            preferences: snapshot.volumePreferences
        ) {
            guard let mapping = snapshot.matchGesture(adjustment.trigger) else { continue }
            activeVolumeMapping = mapping
            onContinuousVolume?(mapping, adjustment.stepCount)
        }
    }

    func receiveHorizontalGesture(_ event: GestureRecognitionEvent) {
        guard !paused, gestureInputRouter.mode == .normal else { return }
        switch event {
        case .horizontalBegan:
            guard
                let mapping = snapshot.matchGesture(.fourFingerHorizontalSwipe),
                mapping.action.kind == .windowSwitcher
            else { return }
            activeWindowSwitcherMapping = mapping
            onInteractiveWindowSwitcher?(mapping, event)
        case .horizontalChanged:
            guard let mapping = activeWindowSwitcherMapping else { return }
            onInteractiveWindowSwitcher?(mapping, event)
        case .horizontalEnded, .horizontalCancelled:
            guard let mapping = activeWindowSwitcherMapping else { return }
            onInteractiveWindowSwitcher?(mapping, event)
            activeWindowSwitcherMapping = nil
        case .discrete, .verticalChanged, .verticalEnded, .verticalCancelled:
            break
        }
    }

    func beginGestureCalibration(
        sessionID: UUID,
        trial: GestureCalibrationTrial
    ) throws -> any GestureCalibrationSessionControlling {
        let interruption = GestureCalibrationInterruptionRelay()
        let lease = try gestureInputRouter.acquireCalibration(
            sessionID: sessionID,
            trial: trial
        ) { [weak self] finishedSessionID in
            Task { @MainActor [weak self] in
                self?.finishGestureCalibration(sessionID: finishedSessionID)
                interruption.routeEnded()
            }
        }
        do {
            cancelActiveContinuousGestures()
            try gestureMonitor.beginCalibrationTrial(sessionID: sessionID, trial: trial)
            keyboardEngine.setCalibrationInputPolicy(
                gestureInputRouter.calibrationKeyboardPolicy
            )
            let session = GestureCalibrationRoutingSession(
                sessionID: sessionID,
                runtime: self,
                lease: lease
            )
            interruption.session = session
            return session
        } catch {
            lease.finish()
            throw error
        }
    }

    func beginGestureInspection(
        sessionID: UUID,
        maximumFramesPerSecond: Int
    ) throws -> any GestureInspectionSessionControlling {
        let lease = try gestureInputRouter.acquireInspection(sessionID: sessionID) {
            [weak self] finishedSessionID in
            Task { @MainActor [weak self] in
                self?.finishGestureInspection(sessionID: finishedSessionID)
            }
        }
        do {
            cancelActiveContinuousGestures()
            try gestureMonitor.beginLiveTouch(
                sessionID: sessionID,
                maximumFramesPerSecond: maximumFramesPerSecond
            )
            keyboardEngine.setCalibrationInputPolicy(nil)
            return GestureInspectionRoutingSession(
                sessionID: sessionID,
                runtime: self,
                lease: lease
            )
        } catch {
            lease.finish()
            throw error
        }
    }

    func prepareGestureCalibrationTrial(
        lease: GestureInputRoutingLease,
        trial: GestureCalibrationTrial
    ) throws {
        guard lease.update(trial: trial) else { throw GestureInputRoutingError.staleSession }
        try gestureMonitor.beginCalibrationTrial(sessionID: lease.sessionID, trial: trial)
        keyboardEngine.setCalibrationInputPolicy(gestureInputRouter.calibrationKeyboardPolicy)
    }

    func gestureCalibrationMeasurement(
        sessionID: UUID,
        timedOut: Bool
    ) throws -> GestureCalibrationMeasurement {
        try gestureMonitor.calibrationMeasurement(sessionID: sessionID, timedOut: timedOut)
    }

    func finishGestureCalibration(sessionID: UUID) {
        gestureMonitor.finishCalibration(sessionID: sessionID)
        keyboardEngine.setCalibrationInputPolicy(nil)
    }

    func finishGestureInspection(sessionID: UUID) {
        gestureMonitor.finishLiveTouch(sessionID: sessionID)
        keyboardEngine.setCalibrationInputPolicy(nil)
    }

    /// Native clicks with exactly `fingerCount` contacts are consumed while the
    /// inspection route is active; the capture ends with the route.
    func setGestureInspectionClickCapture(sessionID: UUID, fingerCount: Int?) {
        gestureInputRouter.setInspectionClickCapture(sessionID: sessionID, fingerCount: fingerCount)
    }

    func receiveProviderStatus(_ status: MultitouchProviderStatus) {
        switch status {
        case .unavailable, .failed:
            // Without frames an exclusive tool can only time out; end it now so
            // its owner hears about the interruption.
            gestureInputRouter.cancelActiveRoute()
        case .starting, .running:
            break
        }
        onMultitouchStatus?(status)
    }

    func cancelActiveContinuousGestures() {
        if let activeWindowSwitcherMapping {
            onInteractiveWindowSwitcher?(activeWindowSwitcherMapping, .horizontalCancelled)
            self.activeWindowSwitcherMapping = nil
        }
        endActiveVolumeGesture()
        cancelActiveCustomGesture()
    }

    /// Every path that drops the active volume mapping reports its end, so its
    /// start time and failure never leak into the next activity record.
    private func endActiveVolumeGesture() {
        if let activeVolumeMapping {
            self.activeVolumeMapping = nil
            onContinuousVolumeEnded?(activeVolumeMapping)
        }
        volumeGestureAccumulator.reset()
    }
}

struct VerticalVolumeAccumulator {
    private var activeFingerCount: Int?
    private var remainder = 0.0

    mutating func reset() {
        activeFingerCount = nil
        remainder = 0
    }

    mutating func process(
        _ event: GestureRecognitionEvent,
        preferences: VolumeAdjustmentPreferences = .default
    ) -> [VolumeGestureAdjustment] {
        switch event {
        case let .verticalChanged(fingerCount, deltaY):
            guard (4...5).contains(fingerCount), deltaY.isFinite else {
                reset()
                return []
            }
            if activeFingerCount != fingerCount {
                activeFingerCount = fingerCount
                remainder = 0
            }
            remainder += deltaY
            let movementPerStep = preferences.movementPerStep
            let stepCount = Int(abs(remainder) / movementPerStep)
            guard stepCount > 0 else { return [] }
            guard let trigger = trigger(fingerCount: fingerCount, movesUp: remainder > 0) else {
                return []
            }
            remainder -= (remainder > 0 ? 1 : -1) * movementPerStep * Double(stepCount)
            return [.init(trigger: trigger, stepCount: stepCount)]

        case .verticalEnded, .verticalCancelled:
            reset()
            return []

        case .discrete, .horizontalBegan, .horizontalChanged, .horizontalEnded, .horizontalCancelled:
            return []
        }
    }

    private func trigger(fingerCount: Int, movesUp: Bool) -> TriggerKind? {
        switch (fingerCount, movesUp) {
        case (4, true): .fourFingerSwipeUp
        case (4, false): .fourFingerSwipeDown
        case (5, true): .fiveFingerSwipeUp
        case (5, false): .fiveFingerSwipeDown
        default: nil
        }
    }
}

struct VolumeGestureAdjustment: Equatable {
    let trigger: TriggerKind
    let stepCount: Int
}
