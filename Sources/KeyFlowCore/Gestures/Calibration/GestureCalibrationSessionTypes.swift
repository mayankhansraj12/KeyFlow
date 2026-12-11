import Foundation

public struct GestureCalibrationContext: Equatable, Sendable {
    public let sessionID: UUID
    public let generation: UInt64

    public init(sessionID: UUID, generation: UInt64) {
        self.sessionID = sessionID
        self.generation = generation
    }
}

public enum GestureCalibrationBlockReason: Equatable, Sendable {
    case providerUnavailable
    case mappingsPaused
    /// Another calibration or Studio inspection owns gesture input.
    case sessionAlreadyActive
}

public enum GestureCalibrationFailure: Equatable, Sendable {
    /// No expected contact arrived while a step waited, so input was restored.
    case preparationTimedOut
    case providerStopped
    case configurationChanged
    /// Sleep, screen lock, minimizing, pausing, or another runtime interruption.
    case lifecycleInterrupted
    case internalInvariant
}

public enum GestureCalibrationOutcome: Equatable, Sendable {
    case appliedCalibration
    case restoredProductionDefaults
    case keptCurrentSettings
}

public enum GestureCalibrationFeedback: Equatable, Sendable {
    case accepted
    case retry(GestureCalibrationRetryReason)
}

public enum GestureCalibrationPersistenceSelection: Equatable, Sendable {
    case candidate(GestureCalibrationCandidate)
    case productionDefaults
}

public enum GestureCalibrationState: Equatable, Sendable {
    case idle
    case preflight(GestureCalibrationContext)
    case blocked(GestureCalibrationContext, GestureCalibrationBlockReason)
    case preparing(GestureCalibrationContext, GestureCalibrationTrial, completed: Int, total: Int)
    case collecting(GestureCalibrationContext, GestureCalibrationTrial, completed: Int, total: Int)
    case evaluating(GestureCalibrationContext, GestureCalibrationTrial, completed: Int, total: Int)
    case feedback(
        GestureCalibrationContext,
        GestureCalibrationTrial,
        GestureCalibrationFeedback,
        completed: Int,
        total: Int
    )
    case analyzing(GestureCalibrationContext, completed: Int, total: Int)
    case reviewing(
        GestureCalibrationContext,
        GestureCalibrationCandidate,
        persistenceError: String?
    )
    case fallback(
        GestureCalibrationContext,
        GestureCalibrationRetryReason,
        persistenceError: String?
    )
    case applying(
        GestureCalibrationContext,
        GestureCalibrationPersistenceSelection
    )
    case completed(GestureCalibrationContext, GestureCalibrationOutcome)
    case cancelled(GestureCalibrationContext)
    case failed(GestureCalibrationContext, GestureCalibrationFailure)

    public var context: GestureCalibrationContext? {
        switch self {
        case .idle: nil
        case let .preflight(context), let .blocked(context, _),
            let .preparing(context, _, _, _), let .collecting(context, _, _, _),
            let .evaluating(context, _, _, _), let .feedback(context, _, _, _, _),
            let .analyzing(context, _, _), let .reviewing(context, _, _),
            let .fallback(context, _, _),
            let .applying(context, _), let .completed(context, _), let .cancelled(context),
            let .failed(context, _):
            context
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .blocked, .completed, .cancelled, .failed: true
        case .idle, .preflight, .preparing, .collecting, .evaluating, .feedback,
            .analyzing, .reviewing, .fallback, .applying:
            false
        }
    }
}

public enum GestureCalibrationCommand: Sendable {
    case start(sessionID: UUID)
    case preflightSucceeded(GestureCalibrationContext)
    case preflightBlocked(GestureCalibrationContext, GestureCalibrationBlockReason)
    case beginCollection(GestureCalibrationContext)
    case measurementReceived(GestureCalibrationContext, GestureCalibrationMeasurement)
    case evaluationCompleted(GestureCalibrationContext, GestureCalibrationTrialEvaluation)
    case continueAfterFeedback(GestureCalibrationContext)
    case retry(GestureCalibrationContext)
    case analysisCompleted(GestureCalibrationContext, GestureCalibrationAnalysisResult)
    case applyCandidate(GestureCalibrationContext)
    case useDefaults(GestureCalibrationContext)
    case keepCurrent(GestureCalibrationContext)
    case persistenceSucceeded(GestureCalibrationContext)
    case persistenceFailed(GestureCalibrationContext, message: String)
    case recalibrate(GestureCalibrationContext)
    case cancel(GestureCalibrationContext)
    case fail(GestureCalibrationContext, GestureCalibrationFailure)
}

public enum GestureCalibrationEffect: Equatable, Sendable {
    case runPreflight(GestureCalibrationContext)
    case prepareTrial(GestureCalibrationContext, GestureCalibrationTrial)
    case beginCapture(GestureCalibrationContext, GestureCalibrationTrial)
    case evaluate(GestureCalibrationContext, GestureCalibrationMeasurement)
    case analyze(GestureCalibrationContext, [GestureCalibrationMeasurement])
    case persist(GestureCalibrationContext, GestureCalibrationPersistenceSelection)
    case cleanup(sessionID: UUID)
}

public enum GestureCalibrationTransitionDisposition: Equatable, Sendable {
    case accepted
    case ignoredStaleCallback
    case rejectedInvalidState
    case rejectedMismatchedTrial
    case rejectedEmptyPlan
}

public struct GestureCalibrationTransition: Equatable, Sendable {
    public let disposition: GestureCalibrationTransitionDisposition
    public let state: GestureCalibrationState
    public let effects: [GestureCalibrationEffect]
}

extension GestureCalibrationCommand {
    var context: GestureCalibrationContext? {
        switch self {
        case .start: nil
        case let .preflightSucceeded(context), let .preflightBlocked(context, _),
            let .beginCollection(context), let .measurementReceived(context, _),
            let .evaluationCompleted(context, _), let .continueAfterFeedback(context),
            let .retry(context), let .analysisCompleted(context, _),
            let .applyCandidate(context), let .useDefaults(context), let .keepCurrent(context),
            let .persistenceSucceeded(context), let .persistenceFailed(context, _),
            let .recalibrate(context), let .cancel(context), let .fail(context, _):
            context
        }
    }
}
