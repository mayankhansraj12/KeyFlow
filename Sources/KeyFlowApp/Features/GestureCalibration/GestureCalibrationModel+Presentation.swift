import Foundation
import KeyFlowCore

extension GestureCalibrationModel {
    var currentTrial: GestureCalibrationTrial? {
        switch state {
        case let .preparing(_, trial, _, _), let .collecting(_, trial, _, _),
            let .evaluating(_, trial, _, _), let .feedback(_, trial, _, _, _):
            trial
        case .idle, .preflight, .blocked, .analyzing, .reviewing, .fallback, .applying,
            .completed, .cancelled, .failed:
            nil
        }
    }

    var progress: (completed: Int, total: Int) {
        switch state {
        case let .preparing(_, _, completed, total),
            let .collecting(_, _, completed, total),
            let .evaluating(_, _, completed, total),
            let .feedback(_, _, _, completed, total),
            let .analyzing(_, completed, total):
            (completed, total)
        case .reviewing, .fallback, .applying, .completed:
            (acceptedTrialCount, plannedTrialCount)
        case .idle, .preflight, .blocked, .cancelled, .failed: (0, 0)
        }
    }

    var candidate: GestureCalibrationCandidate? {
        guard case let .reviewing(_, candidate, _) = state else { return nil }
        return candidate
    }

    var retryReason: GestureCalibrationRetryReason? {
        guard case let .feedback(_, _, .retry(reason), _, _) = state else { return nil }
        return reason
    }

    var analysisFailureReason: GestureCalibrationRetryReason? {
        guard case let .fallback(_, reason, _) = state else { return nil }
        return reason
    }

    var acceptedNegativeControlDetectedActivity: Bool? {
        guard case let .feedback(_, trial, .accepted, _, _) = state,
            trial.kind.isNegativeControl,
            let measurement = acceptedMeasurements.last(where: { $0.trial.id == trial.id })
        else { return nil }
        return !measurement.observedEvents.isEmpty
    }

    var persistenceError: String? {
        switch state {
        case let .reviewing(_, _, error), let .fallback(_, _, error): error
        default: nil
        }
    }

    /// The next trial ignores contacts that are already down, so only the
    /// gesture's own fingers block Next; a resting pointer finger never does.
    var canAdvance: Bool {
        guard case let .feedback(_, trial, .accepted, _, _) = state else { return false }
        return contactCount <= 1 || contactCount < trial.expectedFingerCount
    }

    /// A save cannot be undone once it starts, so Cancel is unavailable while applying.
    var canCancel: Bool {
        !state.isTerminal && !isApplying
    }

    var isApplying: Bool {
        if case .applying = state { return true }
        return false
    }

    /// Shown when a trial's fingers lift before its click, resting sample, or
    /// stillness check completes; that touch is discarded and the next one
    /// starts over.
    static func earlyLiftMessage(for trial: GestureCalibrationTrial) -> String {
        let fingers = trial.expectedFingerCount
        return switch trial.kind {
        case .physicalClick:
            "Lifted before the click. Touch with all \(fingers) fingers, press once, release, then lift."
        case .neutralContacts:
            "Lifted too soon. Rest all \(fingers) fingers until KeyFlow confirms a stable sample."
        case .tap, .verticalSweep, .horizontalSweep, .diagonalRejection, .stillnessRejection:
            "Lifted too soon. Touch with all \(fingers) fingers and stay still until the check completes."
        }
    }
}
