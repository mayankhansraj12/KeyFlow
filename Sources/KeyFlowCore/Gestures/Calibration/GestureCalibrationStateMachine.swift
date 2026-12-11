import Foundation

public struct GestureCalibrationStateMachine: Sendable {
    public private(set) var state: GestureCalibrationState = .idle
    public private(set) var acceptedMeasurements: [GestureCalibrationMeasurement] = []

    private let baseTrials: [GestureCalibrationTrial]
    private var trials: [GestureCalibrationTrial]
    private var currentTrialIndex = 0
    private var generation: UInt64 = 0
    private var pendingMeasurement: GestureCalibrationMeasurement?
    private var reviewCandidate: GestureCalibrationCandidate?
    private var fallbackReason: GestureCalibrationRetryReason?
    private var emittedCleanup = false

    public init(trials: [GestureCalibrationTrial]) {
        baseTrials = trials
        self.trials = trials
    }

    @discardableResult
    public mutating func handle(_ command: GestureCalibrationCommand) -> GestureCalibrationTransition {
        if case let .start(sessionID) = command {
            return start(sessionID: sessionID)
        }
        guard let suppliedContext = command.context else {
            return transition(.rejectedInvalidState)
        }
        guard suppliedContext == state.context else {
            return transition(.ignoredStaleCallback)
        }

        switch command {
        case .start:
            return transition(.rejectedInvalidState)
        case .preflightSucceeded:
            guard case .preflight = state else { return transition(.rejectedInvalidState) }
            return prepareCurrentTrial()
        case let .preflightBlocked(_, reason):
            // Input ownership is acquired while preparing a trial, so a conflict
            // found there blocks the session exactly like a preflight conflict.
            guard isPreflightOrPreparing else { return transition(.rejectedInvalidState) }
            let context = advanceContext()
            state = .blocked(context, reason)
            return acceptedTransition(cleanupIfNeeded())
        case .beginCollection:
            guard case let .preparing(_, trial, completed, total) = state else {
                return transition(.rejectedInvalidState)
            }
            let context = advanceContext()
            state = .collecting(context, trial, completed: completed, total: total)
            return acceptedTransition([.beginCapture(context, trial)])
        case let .measurementReceived(_, measurement):
            guard case let .collecting(_, trial, completed, total) = state else {
                return transition(.rejectedInvalidState)
            }
            guard measurement.trial == trial else {
                return transition(.rejectedMismatchedTrial)
            }
            pendingMeasurement = measurement
            let context = advanceContext()
            state = .evaluating(context, trial, completed: completed, total: total)
            return acceptedTransition([.evaluate(context, measurement)])
        case let .evaluationCompleted(_, evaluation):
            return completeEvaluation(evaluation)
        case .continueAfterFeedback:
            return continueAfterFeedback()
        case .retry:
            return retryCurrentTrial()
        case let .analysisCompleted(_, result):
            return completeAnalysis(result)
        case .applyCandidate:
            guard case let .reviewing(_, candidate, _) = state else {
                return transition(.rejectedInvalidState)
            }
            return beginPersistence(.candidate(candidate))
        case .useDefaults:
            guard isReviewState else { return transition(.rejectedInvalidState) }
            return beginPersistence(.productionDefaults)
        case .keepCurrent:
            guard isReviewState else { return transition(.rejectedInvalidState) }
            let context = advanceContext()
            state = .completed(context, .keptCurrentSettings)
            return acceptedTransition(cleanupIfNeeded())
        case .persistenceSucceeded:
            guard case let .applying(_, selection) = state else {
                return transition(.rejectedInvalidState)
            }
            let context = advanceContext()
            switch selection {
            case .candidate: state = .completed(context, .appliedCalibration)
            case .productionDefaults: state = .completed(context, .restoredProductionDefaults)
            }
            return acceptedTransition(cleanupIfNeeded())
        case let .persistenceFailed(_, message):
            guard case .applying = state else {
                return transition(.rejectedInvalidState)
            }
            let context = advanceContext()
            if let candidate = reviewCandidate {
                state = .reviewing(context, candidate, persistenceError: message)
            } else if let reason = fallbackReason {
                state = .fallback(context, reason, persistenceError: message)
            } else {
                return failInvariant()
            }
            return acceptedTransition([])
        case .recalibrate:
            guard isReviewState else { return transition(.rejectedInvalidState) }
            resetProgress()
            return prepareCurrentTrial()
        case .cancel:
            guard !state.isTerminal else { return transition(.rejectedInvalidState) }
            guard case .applying = state else {
                let context = advanceContext()
                state = .cancelled(context)
                return acceptedTransition(cleanupIfNeeded())
            }
            return transition(.rejectedInvalidState)
        case let .fail(_, failure):
            guard !state.isTerminal else { return transition(.rejectedInvalidState) }
            let context = advanceContext()
            state = .failed(context, failure)
            return acceptedTransition(cleanupIfNeeded())
        }
    }

    private mutating func start(sessionID: UUID) -> GestureCalibrationTransition {
        guard state == .idle || state.isTerminal else {
            return transition(.rejectedInvalidState)
        }
        guard !baseTrials.isEmpty else { return transition(.rejectedEmptyPlan) }
        resetProgress()
        generation = 0
        emittedCleanup = false
        let context = advanceContext(sessionID: sessionID)
        state = .preflight(context)
        return acceptedTransition([.runPreflight(context)])
    }

    private mutating func prepareCurrentTrial() -> GestureCalibrationTransition {
        guard trials.indices.contains(currentTrialIndex) else {
            return failInvariant()
        }
        let trial = trials[currentTrialIndex]
        let context = advanceContext()
        state = .preparing(
            context,
            trial,
            completed: acceptedMeasurements.count,
            total: trials.count
        )
        return acceptedTransition([.prepareTrial(context, trial)])
    }

    private mutating func completeEvaluation(
        _ evaluation: GestureCalibrationTrialEvaluation
    ) -> GestureCalibrationTransition {
        guard case let .evaluating(_, trial, completed, total) = state,
            let pendingMeasurement,
            pendingMeasurement.trial == trial
        else { return transition(.rejectedInvalidState) }

        let feedback: GestureCalibrationFeedback
        switch evaluation {
        case let .accepted(measurement):
            guard measurement == pendingMeasurement else {
                return transition(.rejectedMismatchedTrial)
            }
            acceptedMeasurements.append(measurement)
            feedback = .accepted
        case .retry(.falsePositive) where trial.kind.isNegativeControl:
            // A reaction to a labelled negative control is calibration evidence,
            // not a capture failure. Preserve it so threshold derivation and
            // deterministic replay can prove that the candidate removes it.
            acceptedMeasurements.append(pendingMeasurement)
            feedback = .accepted
        case let .retry(reason):
            feedback = .retry(reason)
        }
        self.pendingMeasurement = nil
        let context = advanceContext()
        state = .feedback(
            context,
            trial,
            feedback,
            completed: feedback == .accepted ? completed + 1 : completed,
            total: total
        )
        return acceptedTransition([])
    }

    private mutating func continueAfterFeedback() -> GestureCalibrationTransition {
        guard case let .feedback(_, _, feedback, _, total) = state,
            feedback == .accepted
        else { return transition(.rejectedInvalidState) }

        if currentTrialIndex + 1 < trials.count {
            currentTrialIndex += 1
            return prepareCurrentTrial()
        }
        let context = advanceContext()
        state = .analyzing(context, completed: acceptedMeasurements.count, total: total)
        return acceptedTransition([.analyze(context, acceptedMeasurements)])
    }

    private mutating func retryCurrentTrial() -> GestureCalibrationTransition {
        guard case let .feedback(_, trial, feedback, _, _) = state,
            case .retry = feedback
        else { return transition(.rejectedInvalidState) }
        guard let retried = try? trial.retry() else {
            // Keep every accepted trial and let the user keep current settings,
            // restore defaults, or recalibrate instead of discarding the session.
            let context = advanceContext()
            fallbackReason = .attemptLimitReached
            state = .fallback(context, .attemptLimitReached, persistenceError: nil)
            return acceptedTransition([])
        }
        trials[currentTrialIndex] = retried
        return prepareCurrentTrial()
    }

    private mutating func completeAnalysis(
        _ result: GestureCalibrationAnalysisResult
    ) -> GestureCalibrationTransition {
        guard case .analyzing = state else { return transition(.rejectedInvalidState) }
        switch result {
        case let .ready(candidate):
            reviewCandidate = candidate
            let context = advanceContext()
            state = .reviewing(context, candidate, persistenceError: nil)
            return acceptedTransition([])
        case let .needsRetry(reason):
            let context = advanceContext()
            fallbackReason = reason
            state = .fallback(context, reason, persistenceError: nil)
            return acceptedTransition([])
        }
    }

    private mutating func beginPersistence(
        _ selection: GestureCalibrationPersistenceSelection
    ) -> GestureCalibrationTransition {
        let context = advanceContext()
        state = .applying(context, selection)
        return acceptedTransition([.persist(context, selection)])
    }

    private mutating func failInvariant() -> GestureCalibrationTransition {
        let context = advanceContext()
        state = .failed(context, .internalInvariant)
        return acceptedTransition(cleanupIfNeeded())
    }

    private mutating func resetProgress() {
        trials = baseTrials
        currentTrialIndex = 0
        acceptedMeasurements.removeAll(keepingCapacity: true)
        pendingMeasurement = nil
        reviewCandidate = nil
        fallbackReason = nil
    }

    private var isPreflightOrPreparing: Bool {
        if case .preflight = state { return true }
        if case .preparing = state { return true }
        return false
    }

    private var isReviewState: Bool {
        if case .reviewing = state { return true }
        if case .fallback = state { return true }
        return false
    }

    private mutating func advanceContext(sessionID: UUID? = nil) -> GestureCalibrationContext {
        generation &+= 1
        let activeSessionID = sessionID ?? state.context?.sessionID ?? UUID()
        return GestureCalibrationContext(sessionID: activeSessionID, generation: generation)
    }

    private mutating func cleanupIfNeeded() -> [GestureCalibrationEffect] {
        guard !emittedCleanup, let sessionID = state.context?.sessionID else { return [] }
        emittedCleanup = true
        return [.cleanup(sessionID: sessionID)]
    }

    private func acceptedTransition(
        _ effects: [GestureCalibrationEffect]
    ) -> GestureCalibrationTransition {
        GestureCalibrationTransition(disposition: .accepted, state: state, effects: effects)
    }

    private func transition(
        _ disposition: GestureCalibrationTransitionDisposition
    ) -> GestureCalibrationTransition {
        GestureCalibrationTransition(disposition: disposition, state: state, effects: [])
    }
}
