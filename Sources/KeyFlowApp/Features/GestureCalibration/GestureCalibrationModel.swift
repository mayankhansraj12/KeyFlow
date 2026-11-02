import Foundation
import KeyFlowCore

typealias GestureCalibrationSessionFactory =
    @MainActor (UUID, GestureCalibrationTrial) throws -> any GestureCalibrationSessionControlling

@MainActor
final class GestureCalibrationModel: ObservableObject {
    @Published private(set) var state: GestureCalibrationState = .idle
    @Published private(set) var contactCount = 0
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var maximumMovement = 0.0
    @Published private(set) var recognitionPhase: GestureCalibrationRecognitionPhase = .waiting
    @Published private(set) var suppressionIsDegraded = false
    @Published private(set) var statusMessage = "Preparing calibration…"

    let mode: GestureCalibrationMode
    let plannedTrialCount: Int

    /// Only the newest session may clear the shared snapshot handler, so a
    /// closing window cannot detach a session that replaced it.
    private static weak var snapshotHandlerOwner: GestureCalibrationModel?
    private static let liftToBeginMessage = "Lift every finger, then begin this step."

    private let appModel: AppModel
    private let timing: GestureCalibrationTiming
    private let beginSession: GestureCalibrationSessionFactory
    private let analysisRequirements: GestureCalibrationRequirements
    private var machine: GestureCalibrationStateMachine
    private var routingSession: (any GestureCalibrationSessionControlling)?
    private var lifecycleObserver: GestureCalibrationLifecycleObserver?
    private var timeoutTask: Task<Void, Never>?
    private var holdTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var acquisitionRetryTask: Task<Void, Never>?
    private var collectionPerformance: KeyFlowPerformanceInterval?
    private var trialCompleted = false
    private var physicalClickCompleted = false
    private var holdRequirementSatisfied = false
    private var started = false
    private var closeAfterPersistence = false
    private var retriedAcquisition = false
    private var routeRevision = 0

    init(
        appModel: AppModel,
        mode: GestureCalibrationMode,
        trials: [GestureCalibrationTrial]? = nil,
        timing: GestureCalibrationTiming = .standard,
        sessionFactory: GestureCalibrationSessionFactory? = nil
    ) {
        self.appModel = appModel
        self.mode = mode
        self.timing = timing
        beginSession =
            sessionFactory ?? { sessionID, trial in
                try appModel.beginGestureCalibration(sessionID: sessionID, trial: trial)
            }
        let trials =
            trials ?? (try? GestureCalibrationTrialPlan.plan(for: mode, settings: appModel.gestureSettings)) ?? []
        plannedTrialCount = trials.count
        machine = GestureCalibrationStateMachine(trials: trials)
        let kinds = Set(trials.map(\.kind))
        analysisRequirements = GestureCalibrationRequirements(
            minimumAcceptedAttempts: Dictionary(
                uniqueKeysWithValues: GestureCalibrationTrialKind.allCases.map {
                    ($0, kinds.contains($0) ? 1 : 0)
                }
            )
        )
    }

    var acceptedTrialCount: Int { machine.acceptedMeasurements.count }

    var acceptedMeasurements: [GestureCalibrationMeasurement] { machine.acceptedMeasurements }

    var hasAppliedProfile: Bool { appModel.gestureSettings.calibrationProfile != nil }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        lifecycleObserver = GestureCalibrationLifecycleObserver { [weak self] in
            self?.handleLifecycleInterruption()
        }
        process(machine.handle(.start(sessionID: UUID())))
    }

    func advance() { send(GestureCalibrationCommand.continueAfterFeedback) }
    func retry() { send(GestureCalibrationCommand.retry) }
    func applyCandidate() { send(GestureCalibrationCommand.applyCandidate) }
    func useDefaults() { send(GestureCalibrationCommand.useDefaults) }
    func keepCurrentSettings() { send(GestureCalibrationCommand.keepCurrent) }
    func recalibrate() { send(GestureCalibrationCommand.recalibrate) }

    func cancel() {
        if isApplying {
            // The atomic save finishes; the session then ends without the window.
            closeAfterPersistence = true
            return
        }
        guard let context = state.context, !state.isTerminal else { return }
        process(machine.handle(.cancel(context)))
    }

    /// Sleep, screen lock, user switching, or minimizing ends any capture so a
    /// session never resumes from stale contacts. Review screens hold no input.
    func handleLifecycleInterruption() {
        guard holdsInput, let context = state.context else { return }
        process(machine.handle(.fail(context, .lifecycleInterrupted)))
    }

    /// The runtime already ended the route, for example after a pause, a
    /// provider stop, or a configuration change.
    func handleRouteInterruption() {
        guard holdsInput, let context = state.context else { return }
        let failure: GestureCalibrationFailure =
            if appModel.multitouchStatus != .running {
                .providerStopped
            } else if appModel.revision != routeRevision {
                .configurationChanged
            } else {
                .lifecycleInterrupted
            }
        process(machine.handle(.fail(context, failure)))
    }

    /// States that own exclusive gesture input. Analysis, review, fallback, and
    /// saving never hold it, so normal gestures work while the window lingers.
    private var holdsInput: Bool {
        switch state {
        case .preflight, .preparing, .collecting, .evaluating, .feedback: true
        case .idle, .blocked, .analyzing, .reviewing, .fallback, .applying, .completed,
            .cancelled, .failed:
            false
        }
    }

    private func send(_ command: (GestureCalibrationContext) -> GestureCalibrationCommand) {
        guard let context = state.context else { return }
        process(machine.handle(command(context)))
    }

    private func process(_ transition: GestureCalibrationTransition) {
        guard transition.disposition == .accepted else { return }
        state = transition.state
        for effect in transition.effects { perform(effect) }
        if case let .feedback(context, _, _, _, _) = state, state == transition.state {
            armIdleTimeout(for: context)
        }
        if !holdsInput { releaseInput() }
    }

    private func perform(_ effect: GestureCalibrationEffect) {
        switch effect {
        case let .runPreflight(context): runPreflight(context)
        case let .prepareTrial(context, trial): prepare(context: context, trial: trial)
        case let .beginCapture(context, trial): beginCapture(context: context, trial: trial)
        case let .evaluate(context, measurement): evaluate(context: context, measurement: measurement)
        case let .analyze(context, measurements): analyze(context: context, measurements: measurements)
        case let .persist(context, selection): persist(context: context, selection: selection)
        case .cleanup: cleanup()
        }
    }

    private func runPreflight(_ context: GestureCalibrationContext) {
        if appModel.isPaused {
            process(machine.handle(.preflightBlocked(context, .mappingsPaused)))
            return
        }
        guard appModel.multitouchStatus == .running else {
            process(machine.handle(.preflightBlocked(context, .providerUnavailable)))
            return
        }
        suppressionIsDegraded = !appModel.accessibilityGranted || !appModel.inputMonitoringGranted
        process(machine.handle(.preflightSucceeded(context)))
    }

    private func prepare(context: GestureCalibrationContext, trial: GestureCalibrationTrial) {
        cancelTrialTimers()
        do {
            installSnapshotHandler()
            if let routingSession {
                try routingSession.prepare(trial: trial)
            } else {
                let session = try beginSession(context.sessionID, trial)
                session.onInterrupted = { [weak self] in self?.handleRouteInterruption() }
                routingSession = session
                routeRevision = appModel.revision
            }
            retriedAcquisition = false
            contactCount = 0
            elapsed = 0
            maximumMovement = 0
            recognitionPhase = .waiting
            trialCompleted = false
            physicalClickCompleted = false
            holdRequirementSatisfied = false
            statusMessage = trial.instructionDetail
            process(machine.handle(.beginCollection(context)))
        } catch GestureInputRoutingError.sessionAlreadyActive where routingSession == nil {
            retryAcquisitionOrBlock(context: context, trial: trial)
        } catch {
            process(machine.handle(.fail(context, .internalInvariant)))
        }
    }

    /// A replaced calibration window releases input when it disappears, which
    /// can be just after the new window starts. Another owner blocks the session.
    private func retryAcquisitionOrBlock(context: GestureCalibrationContext, trial: GestureCalibrationTrial) {
        guard !retriedAcquisition else {
            process(machine.handle(.preflightBlocked(context, .sessionAlreadyActive)))
            return
        }
        retriedAcquisition = true
        let delay = timing.acquisitionRetryDelay
        acquisitionRetryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, state.context == context else { return }
            prepare(context: context, trial: trial)
        }
    }

    private func beginCapture(context: GestureCalibrationContext, trial _: GestureCalibrationTrial) {
        collectionPerformance?.end()
        collectionPerformance = KeyFlowPerformance.begin(
            "CalibrationCollect",
            using: KeyFlowPerformance.calibration
        )
        armIdleTimeout(for: context)
    }

    private func receive(_ snapshot: GestureCalibrationLiveSnapshot) {
        guard snapshot.sessionID == state.context?.sessionID,
            let trial = currentTrial,
            snapshot.trialID == trial.id
        else { return }
        contactCount = snapshot.contactCount
        elapsed = snapshot.elapsed
        maximumMovement = snapshot.maximumMovement
        recognitionPhase = snapshot.recognitionPhase
        physicalClickCompleted = physicalClickCompleted || snapshot.didCompletePhysicalClick

        guard case let .collecting(context, _, _, _) = state, !trialCompleted else { return }
        if snapshot.awaitingCleanStart {
            statusMessage = Self.liftToBeginMessage
        } else if let discarded = snapshot.discardedContactCount, discarded > 1 {
            statusMessage =
                "Only \(discarded) of \(trial.expectedFingerCount) fingers touched before lifting. Try again with all \(trial.expectedFingerCount)."
        } else if statusMessage == Self.liftToBeginMessage {
            statusMessage = trial.instructionDetail
        }
        if snapshot.reachedExpectedContacts { startTrialTimeout(context: context, trial: trial) }
        if trial.kind == .neutralContacts || trial.kind == .stillnessRejection {
            updateHoldTimer(snapshot: snapshot, context: context, trial: trial)
        }
        if snapshot.didOverflow {
            finishTrial(context: context, timedOut: false)
            return
        }
        guard snapshot.didRelease, snapshot.reachedExpectedContacts else { return }
        // Neutral trials finish at the hold, so a release here is early; the next landing starts over.
        let liftedEarly =
            trial.kind == .neutralContacts
            || (trial.kind == .physicalClick && !physicalClickCompleted)
            || (trial.kind == .stillnessRejection && !holdRequirementSatisfied)
        guard liftedEarly else { return finishTrial(context: context, timedOut: false) }
        if timeoutTask != nil {
            cancelTrialTimers()
            armIdleTimeout(for: context)
        }
        statusMessage = Self.earlyLiftMessage(for: trial)
    }

    /// The trial clock starts when the expected contacts first land, so reading
    /// the instruction or a staggered landing never consumes the trial duration.
    private func startTrialTimeout(context: GestureCalibrationContext, trial: GestureCalibrationTrial) {
        guard timeoutTask == nil else { return }
        idleTask?.cancel()
        idleTask = nil
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(trial.maximumDuration))
            guard !Task.isCancelled else { return }
            self?.finishTrial(context: context, timedOut: true)
        }
    }

    private func armIdleTimeout(for context: GestureCalibrationContext) {
        idleTask?.cancel()
        let timeout = timing.idleTimeout
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self, state.context == context, holdsInput else { return }
            process(machine.handle(.fail(context, .preparationTimedOut)))
        }
    }

    private func updateHoldTimer(
        snapshot: GestureCalibrationLiveSnapshot,
        context: GestureCalibrationContext,
        trial: GestureCalibrationTrial
    ) {
        guard snapshot.reachedExpectedContacts,
            snapshot.contactCount == trial.expectedFingerCount,
            !holdRequirementSatisfied,
            holdTask == nil
        else {
            if snapshot.contactCount != trial.expectedFingerCount {
                holdTask?.cancel()
                holdTask = nil
            }
            return
        }
        let hold = timing.holdDuration
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: hold)
            guard !Task.isCancelled, let self else { return }
            if trial.kind == .stillnessRejection {
                holdRequirementSatisfied = true
                holdTask = nil
                statusMessage = "Stability confirmed. Lift every finger to finish."
            } else {
                finishTrial(context: context, timedOut: false)
            }
        }
    }

    private func finishTrial(context: GestureCalibrationContext, timedOut: Bool) {
        guard !trialCompleted, state.context == context else { return }
        trialCompleted = true
        collectionPerformance?.end()
        collectionPerformance = nil
        cancelTrialTimers()
        do {
            guard let routingSession else { throw GestureInputRoutingError.staleSession }
            let measurement = try routingSession.measurement(timedOut: timedOut)
            process(machine.handle(.measurementReceived(context, measurement)))
        } catch {
            process(machine.handle(.fail(context, .internalInvariant)))
        }
    }

    private func evaluate(
        context: GestureCalibrationContext,
        measurement: GestureCalibrationMeasurement
    ) {
        let performance = KeyFlowPerformance.begin(
            "CalibrationEvaluate",
            using: KeyFlowPerformance.calibration
        )
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                GestureCalibrationTrialEvaluator.evaluate(measurement)
            }.value
            performance.end()
            guard let self else { return }
            process(machine.handle(.evaluationCompleted(context, result)))
        }
    }

    private func analyze(
        context: GestureCalibrationContext,
        measurements: [GestureCalibrationMeasurement]
    ) {
        statusMessage = "Comparing your profile with KeyFlow defaults…"
        let performance = KeyFlowPerformance.begin(
            "CalibrationAnalyze",
            using: KeyFlowPerformance.calibration
        )
        let requirements = analysisRequirements
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                GestureCalibrationAnalyzer.analyze(
                    measurements: measurements,
                    requirements: requirements
                )
            }.value
            performance.end()
            guard let self else { return }
            process(machine.handle(.analysisCompleted(context, result)))
        }
    }

    private func persist(
        context: GestureCalibrationContext,
        selection: GestureCalibrationPersistenceSelection
    ) {
        statusMessage = "Saving calibration…"
        let performance = KeyFlowPerformance.begin(
            "CalibrationPersist",
            using: KeyFlowPerformance.calibration
        )
        Task { [weak self] in
            guard let self else { return }
            defer { performance.end() }
            do {
                try await appModel.persistGestureCalibration(selection)
                process(machine.handle(.persistenceSucceeded(context)))
            } catch {
                process(
                    machine.handle(
                        .persistenceFailed(context, message: error.localizedDescription)
                    )
                )
            }
            if closeAfterPersistence {
                closeAfterPersistence = false
                cancel()
            }
        }
    }

    private func installSnapshotHandler() {
        Self.snapshotHandlerOwner = self
        appModel.setGestureCalibrationSnapshotHandler { [weak self] snapshot in
            self?.receive(snapshot)
        }
    }

    private func cancelTrialTimers() {
        timeoutTask?.cancel()
        holdTask?.cancel()
        idleTask?.cancel()
        acquisitionRetryTask?.cancel()
        timeoutTask = nil
        holdTask = nil
        idleTask = nil
        acquisitionRetryTask = nil
    }

    private func releaseInput() {
        cancelTrialTimers()
        collectionPerformance?.end()
        collectionPerformance = nil
        guard let routingSession else { return }
        routingSession.onInterrupted = nil
        routingSession.finish()
        self.routingSession = nil
    }

    private func cleanup() {
        releaseInput()
        lifecycleObserver?.stop()
        lifecycleObserver = nil
        if Self.snapshotHandlerOwner === self {
            Self.snapshotHandlerOwner = nil
            appModel.setGestureCalibrationSnapshotHandler(nil)
        }
    }
}
