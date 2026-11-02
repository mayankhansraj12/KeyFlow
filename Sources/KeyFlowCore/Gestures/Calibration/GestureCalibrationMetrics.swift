import Foundation

public enum GestureCalibrationRetryReason: Error, Equatable, Sendable {
    case insufficientFrames(minimum: Int, actual: Int)
    case insufficientAcceptedTrials(
        kind: GestureCalibrationTrialKind,
        minimum: Int,
        actual: Int
    )
    case wrongFingerCount(expected: Int, actual: Int)
    case identityChanged
    case invalidGeometry
    case timedOut
    case captureOverflow
    case releaseMissing
    case excessiveMovement
    case insufficientMovement
    case clickMismatch
    case missingRecognitionEvents
    case wrongDirection
    case wrongAxis
    case falsePositive
    case duplicateTerminalEvent
    case candidateRegressed
    /// A step exhausted its attempts; the session falls back with the accepted
    /// trials preserved instead of discarding them.
    case attemptLimitReached
}

public enum GestureCalibrationTrialEvaluation: Equatable, Sendable {
    case accepted(GestureCalibrationMeasurement)
    case retry(GestureCalibrationRetryReason)
}

public enum GestureCalibrationTrialEvaluator {
    public static func evaluate(
        _ measurement: GestureCalibrationMeasurement
    ) -> GestureCalibrationTrialEvaluation {
        guard !measurement.overflowed else { return .retry(.captureOverflow) }
        guard !measurement.timedOut else { return .retry(.timedOut) }
        guard measurement.identityStayedStable else { return .retry(.identityChanged) }
        guard measurement.frames.allSatisfy(\.hasFiniteGeometry) else {
            return .retry(.invalidGeometry)
        }
        if let invalidCount = measurement.frames.first(where: {
            !(0...5).contains($0.contactCount)
        })?.contactCount {
            return .retry(
                .wrongFingerCount(
                    expected: measurement.trial.expectedFingerCount,
                    actual: invalidCount
                )
            )
        }

        let activeFrames = measurement.expectedContactFrames
        let minimumFrames = minimumFrameCount(for: measurement.trial.kind)
        guard activeFrames.count >= minimumFrames else {
            return .retry(.insufficientFrames(minimum: minimumFrames, actual: activeFrames.count))
        }
        if let wrongCount = disallowedContactCount(in: measurement) {
            return .retry(
                .wrongFingerCount(
                    expected: measurement.trial.expectedFingerCount,
                    actual: wrongCount
                )
            )
        }
        guard (measurement.expectedContactDuration ?? 0) <= measurement.trial.maximumDuration else {
            return .retry(.timedOut)
        }

        switch measurement.trial.kind {
        case .neutralContacts:
            guard maximumMovement(in: measurement) <= 0.015 else {
                return .retry(.excessiveMovement)
            }
            return measurement.observedEvents.isEmpty
                ? .accepted(measurement) : .retry(.falsePositive)
        case .tap:
            return evaluateTap(measurement)
        case .physicalClick:
            return evaluateClick(measurement)
        case .verticalSweep:
            return evaluateVertical(measurement)
        case .horizontalSweep:
            return evaluateHorizontal(measurement)
        case .diagonalRejection:
            return evaluateDiagonal(measurement)
        case .stillnessRejection:
            guard measurement.endedWithFullRelease else { return .retry(.releaseMissing) }
            guard maximumMovement(in: measurement) <= 0.015 else {
                return .retry(.excessiveMovement)
            }
            return measurement.observedEvents.isEmpty
                ? .accepted(measurement) : .retry(.falsePositive)
        }
    }

    /// A diagonal control proves something only when it travels past every
    /// activation distance on both axes, so only axis dominance can reject it.
    static let minimumDiagonalTravel = (
        x: GestureRecognitionThresholds.Limits.horizontalActivationDistance.upperBound,
        y: GestureRecognitionThresholds.Limits.verticalActivationDistance.upperBound
    )
    static let maximumDiagonalRatio = 3.0

    private static func evaluateDiagonal(
        _ measurement: GestureCalibrationMeasurement
    ) -> GestureCalibrationTrialEvaluation {
        guard measurement.endedWithFullRelease else { return .retry(.releaseMissing) }
        let peak = GestureCalibrationGeometry.peakTravel(measurement)
        guard peak.x >= minimumDiagonalTravel.x, peak.y >= minimumDiagonalTravel.y else {
            return .retry(.insufficientMovement)
        }
        guard let net = GestureCalibrationGeometry.netTravel(measurement),
            net.dominanceRatio <= maximumDiagonalRatio,
            matchesExpectedDirection(measurement)
        else { return .retry(.wrongDirection) }
        return measurement.observedEvents.isEmpty
            ? .accepted(measurement) : .retry(.falsePositive)
    }

    private static func evaluateTap(
        _ measurement: GestureCalibrationMeasurement
    ) -> GestureCalibrationTrialEvaluation {
        guard measurement.endedWithFullRelease else { return .retry(.releaseMissing) }
        guard maximumMovement(in: measurement) <= GestureRecognitionThresholds.Limits.tapMaximumMovement.upperBound
        else { return .retry(.excessiveMovement) }

        let expected = tapTrigger(for: measurement.trial.expectedFingerCount)
        let discrete = measurement.observedEvents.compactMap { observed -> TriggerKind? in
            guard case let .discrete(trigger) = observed.event else { return nil }
            return trigger
        }
        guard discrete.count == 1, discrete.first == expected else {
            return .retry(discrete.count > 1 ? .duplicateTerminalEvent : .missingRecognitionEvents)
        }
        guard measurement.observedEvents.count == 1 else {
            return .retry(.duplicateTerminalEvent)
        }
        guard measurement.physicalMouseDownCount == 0, measurement.physicalMouseUpCount == 0 else {
            return .retry(.clickMismatch)
        }
        return .accepted(measurement)
    }

    private static func evaluateClick(
        _ measurement: GestureCalibrationMeasurement
    ) -> GestureCalibrationTrialEvaluation {
        guard measurement.endedWithFullRelease else { return .retry(.releaseMissing) }
        guard measurement.physicalMouseDownCount == 1, measurement.physicalMouseUpCount == 1 else {
            return .retry(.clickMismatch)
        }
        guard measurement.observedEvents.isEmpty else { return .retry(.falsePositive) }
        return .accepted(measurement)
    }

    private static func evaluateVertical(
        _ measurement: GestureCalibrationMeasurement
    ) -> GestureCalibrationTrialEvaluation {
        guard measurement.endedWithFullRelease else { return .retry(.releaseMissing) }
        let changed = measurement.observedEvents.filter {
            if case .verticalChanged = $0.event { return true }
            return false
        }
        let ended = measurement.observedEvents.filter { $0.event == .verticalEnded }
        let hasHorizontalLifecycle = measurement.observedEvents.contains {
            switch $0.event {
            case .horizontalBegan, .horizontalChanged, .horizontalEnded, .horizontalCancelled:
                true
            case .discrete, .verticalChanged, .verticalEnded, .verticalCancelled: false
            }
        }
        guard !hasHorizontalLifecycle else { return .retry(.wrongAxis) }
        let hasUnexpectedEvent = measurement.observedEvents.contains {
            switch $0.event {
            case .discrete, .verticalCancelled: true
            case .verticalChanged, .verticalEnded, .horizontalBegan, .horizontalChanged,
                .horizontalEnded, .horizontalCancelled:
                false
            }
        }
        guard !hasUnexpectedEvent else { return .retry(.missingRecognitionEvents) }
        guard changed.count >= 2, ended.count == 1 else {
            return .retry(ended.count > 1 ? .duplicateTerminalEvent : .missingRecognitionEvents)
        }
        guard matchesExpectedDirection(measurement) else { return .retry(.wrongDirection) }
        return .accepted(measurement)
    }

    private static func evaluateHorizontal(
        _ measurement: GestureCalibrationMeasurement
    ) -> GestureCalibrationTrialEvaluation {
        guard measurement.endedWithFullRelease else { return .retry(.releaseMissing) }
        let began = measurement.observedEvents.filter {
            if case .horizontalBegan = $0.event { return true }
            return false
        }
        let changed = measurement.observedEvents.filter {
            if case .horizontalChanged = $0.event { return true }
            return false
        }
        let ended = measurement.observedEvents.filter {
            if case .horizontalEnded = $0.event { return true }
            return false
        }
        let hasVerticalLifecycle = measurement.observedEvents.contains {
            switch $0.event {
            case .verticalChanged, .verticalEnded, .verticalCancelled: true
            case .discrete, .horizontalBegan, .horizontalChanged, .horizontalEnded,
                .horizontalCancelled:
                false
            }
        }
        guard !hasVerticalLifecycle else { return .retry(.wrongAxis) }
        let hasUnexpectedEvent = measurement.observedEvents.contains {
            switch $0.event {
            case .discrete, .horizontalCancelled: true
            case .verticalChanged, .verticalEnded, .verticalCancelled, .horizontalBegan,
                .horizontalChanged, .horizontalEnded:
                false
            }
        }
        guard !hasUnexpectedEvent else { return .retry(.missingRecognitionEvents) }
        guard began.count == 1, !changed.isEmpty, ended.count == 1 else {
            return .retry((began.count > 1 || ended.count > 1) ? .duplicateTerminalEvent : .missingRecognitionEvents)
        }
        guard matchesExpectedDirection(measurement) else { return .retry(.wrongDirection) }
        return .accepted(measurement)
    }

    private static func minimumFrameCount(for kind: GestureCalibrationTrialKind) -> Int {
        switch kind {
        case .neutralContacts, .stillnessRejection: 20
        case .tap, .physicalClick, .verticalSweep, .horizontalSweep, .diagonalRejection: 2
        }
    }

    private static func maximumMovement(in measurement: GestureCalibrationMeasurement) -> Double {
        measurement.expectedContactFrames.map(\.maximumContactDisplacement).max() ?? 0
    }

    private static func disallowedContactCount(
        in measurement: GestureCalibrationMeasurement
    ) -> Int? {
        let expected = measurement.trial.expectedFingerCount
        let activeCounts = measurement.activeFrames.map(\.contactCount)
        guard let firstExpected = activeCounts.firstIndex(of: expected),
            let lastExpected = activeCounts.lastIndex(of: expected)
        else {
            return activeCounts.first
        }

        if let excessive = activeCounts.first(where: { $0 > expected }) {
            return excessive
        }
        let stableRange = activeCounts[firstExpected...lastExpected]
        return stableRange.first(where: { $0 != expected })
    }

    private static func matchesExpectedDirection(_ measurement: GestureCalibrationMeasurement) -> Bool {
        guard let first = measurement.expectedContactFrames.first,
            let last = measurement.expectedContactFrames.last
        else {
            return false
        }
        let deltaX = last.centroidX - first.centroidX
        let deltaY = last.centroidY - first.centroidY
        switch measurement.trial.direction {
        case .up: return deltaY > 0
        case .down: return deltaY < 0
        case .left: return deltaX < 0
        case .right: return deltaX > 0
        case .diagonalUpLeft: return deltaX < 0 && deltaY > 0
        case .diagonalUpRight: return deltaX > 0 && deltaY > 0
        case .diagonalDownLeft: return deltaX < 0 && deltaY < 0
        case .diagonalDownRight: return deltaX > 0 && deltaY < 0
        case nil: return true
        }
    }

    private static func tapTrigger(for fingerCount: Int) -> TriggerKind? {
        switch fingerCount {
        case 3: .threeFingerTap
        case 4: .fourFingerTap
        case 5: .fiveFingerTap
        default: nil
        }
    }
}
