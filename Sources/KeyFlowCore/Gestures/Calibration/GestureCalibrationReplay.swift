import Foundation

/// When and how far from its first full contact frame an intentional sweep
/// committed to its axis during replay.
public struct GestureCalibrationReplayCommit: Equatable, Sendable {
    public enum Axis: Equatable, Sendable, CaseIterable {
        case horizontal
        case vertical
    }

    public let axis: Axis
    public let latency: TimeInterval
    public let travel: Double

    public init(axis: Axis, latency: TimeInterval, travel: Double) {
        self.axis = axis
        self.latency = latency
        self.travel = travel
    }
}

public struct GestureCalibrationReplaySummary: Equatable, Sendable {
    public let evaluatedTrialCount: Int
    public let intentionalTrialCount: Int
    public let acceptedIntentionalTrialCount: Int
    public let negativeControlCount: Int
    public let falsePositiveCount: Int
    public let wrongDirectionCount: Int
    public let wrongAxisCount: Int
    public let duplicateTerminalEventCount: Int
    public let eventOverflowCount: Int
    public let cancellationCount: Int
    public let rejectedIntentionalTrialCount: Int
    public let commits: [GestureCalibrationReplayCommit]

    public init(
        evaluatedTrialCount: Int,
        intentionalTrialCount: Int,
        acceptedIntentionalTrialCount: Int,
        negativeControlCount: Int,
        falsePositiveCount: Int,
        wrongDirectionCount: Int,
        wrongAxisCount: Int,
        duplicateTerminalEventCount: Int,
        eventOverflowCount: Int,
        cancellationCount: Int,
        rejectedIntentionalTrialCount: Int,
        commits: [GestureCalibrationReplayCommit]
    ) {
        self.evaluatedTrialCount = evaluatedTrialCount
        self.intentionalTrialCount = intentionalTrialCount
        self.acceptedIntentionalTrialCount = acceptedIntentionalTrialCount
        self.negativeControlCount = negativeControlCount
        self.falsePositiveCount = falsePositiveCount
        self.wrongDirectionCount = wrongDirectionCount
        self.wrongAxisCount = wrongAxisCount
        self.duplicateTerminalEventCount = duplicateTerminalEventCount
        self.eventOverflowCount = eventOverflowCount
        self.cancellationCount = cancellationCount
        self.rejectedIntentionalTrialCount = rejectedIntentionalTrialCount
        self.commits = commits
    }

    public var medianCommitLatency: TimeInterval? {
        RobustStatistics.median(commits.map(\.latency))
    }

    public func medianCommitLatency(_ axis: GestureCalibrationReplayCommit.Axis) -> TimeInterval? {
        RobustStatistics.median(commits.filter { $0.axis == axis }.map(\.latency))
    }

    public func medianCommitTravel(_ axis: GestureCalibrationReplayCommit.Axis) -> Double? {
        RobustStatistics.median(commits.filter { $0.axis == axis }.map(\.travel))
    }

    public var isQualified: Bool {
        acceptedIntentionalTrialCount == intentionalTrialCount
            && falsePositiveCount == 0
            && wrongDirectionCount == 0
            && wrongAxisCount == 0
            && duplicateTerminalEventCount == 0
            && eventOverflowCount == 0
            && cancellationCount == 0
            && rejectedIntentionalTrialCount == 0
    }
}

public struct GestureCalibrationReplayComparison: Equatable, Sendable {
    /// Tolerances absorb floating-point noise only; one display frame later is worse.
    static let latencyTolerance: TimeInterval = 0.001
    static let travelTolerance = 0.000_1

    public let productionDefault: GestureCalibrationReplaySummary
    public let candidate: GestureCalibrationReplaySummary

    /// No reliability count may regress, and the candidate may commit later or
    /// after more travel only when that buys a measured reliability gain.
    public var candidateIsNoWorse: Bool {
        guard reliabilityIsNoWorse else { return false }
        return improvesReliability || responseIsNoWorse
    }

    public var reliabilityIsNoWorse: Bool {
        candidate.acceptedIntentionalTrialCount >= productionDefault.acceptedIntentionalTrialCount
            && candidate.falsePositiveCount <= productionDefault.falsePositiveCount
            && candidate.wrongDirectionCount <= productionDefault.wrongDirectionCount
            && candidate.wrongAxisCount <= productionDefault.wrongAxisCount
            && candidate.duplicateTerminalEventCount <= productionDefault.duplicateTerminalEventCount
            && candidate.eventOverflowCount <= productionDefault.eventOverflowCount
            && candidate.cancellationCount <= productionDefault.cancellationCount
    }

    public var improvesReliability: Bool {
        reliabilityIsNoWorse
            && (candidate.acceptedIntentionalTrialCount > productionDefault.acceptedIntentionalTrialCount
                || candidate.falsePositiveCount < productionDefault.falsePositiveCount
                || candidate.wrongDirectionCount < productionDefault.wrongDirectionCount
                || candidate.wrongAxisCount < productionDefault.wrongAxisCount
                || candidate.duplicateTerminalEventCount < productionDefault.duplicateTerminalEventCount
                || candidate.cancellationCount < productionDefault.cancellationCount)
    }

    /// Compared per axis, so a faster horizontal commit cannot hide a slower
    /// vertical one.
    public var responseIsNoWorse: Bool {
        GestureCalibrationReplayCommit.Axis.allCases.allSatisfy { axis in
            isNoLater(
                candidate.medianCommitLatency(axis),
                than: productionDefault.medianCommitLatency(axis),
                by: Self.latencyTolerance
            )
                && isNoLater(
                    candidate.medianCommitTravel(axis),
                    than: productionDefault.medianCommitTravel(axis),
                    by: Self.travelTolerance
                )
        }
    }

    private func isNoLater(_ candidate: Double?, than baseline: Double?, by tolerance: Double) -> Bool {
        guard let baseline else { return true }
        guard let candidate else { return false }
        return candidate <= baseline + tolerance
    }
}

public enum GestureCalibrationReplay {
    public static func compare(
        measurements: [GestureCalibrationMeasurement],
        candidate: GestureRecognitionThresholds
    ) -> GestureCalibrationReplayComparison {
        GestureCalibrationReplayComparison(
            productionDefault: evaluate(
                measurements: measurements,
                thresholds: .productionDefault
            ),
            candidate: evaluate(measurements: measurements, thresholds: candidate)
        )
    }

    public static func evaluate(
        measurements: [GestureCalibrationMeasurement],
        thresholds: GestureRecognitionThresholds
    ) -> GestureCalibrationReplaySummary {
        var accumulator = ReplayAccumulator()
        for measurement in measurements where measurement.trial.kind != .physicalClick {
            accumulator.record(replay(measurement, thresholds: thresholds))
        }
        return accumulator.summary
    }

    private static func replay(
        _ measurement: GestureCalibrationMeasurement,
        thresholds: GestureRecognitionThresholds
    ) -> ReplayedTrial {
        var recognizer = MultifingerGestureRecognizer(thresholds: thresholds)
        var events: [GestureCalibrationObservedEvent] = []
        events.reserveCapacity(min(measurement.frames.count, 32))
        var overflowed = false
        var commit: GestureCalibrationReplayCommit?
        let anchor = measurement.expectedContactFrames.first
        let axis = GestureCalibrationGeometry.axis(for: measurement.trial.kind)

        for frame in measurement.frames {
            let generated = recognizer.process(
                points: samples(for: frame),
                timestamp: frame.elapsed,
                verticalResponseMilliseconds: measurement.trial.verticalResponseMilliseconds
            )
            for event in generated {
                if commit == nil, let axis, let anchor, event.isAxisCommit {
                    let travel = GestureCalibrationGeometry.Travel(
                        x: frame.centroidX - anchor.centroidX,
                        y: frame.centroidY - anchor.centroidY
                    )
                    commit = GestureCalibrationReplayCommit(
                        axis: axis == .vertical ? .vertical : .horizontal,
                        latency: max(frame.elapsed - anchor.elapsed, 0),
                        travel: travel.along(axis)
                    )
                }
                guard events.count < GestureCalibrationMeasurement.maximumEventCount else {
                    overflowed = true
                    continue
                }
                events.append(.init(elapsed: frame.elapsed, event: event))
            }
        }

        let replayedMeasurement = try? GestureCalibrationMeasurement(
            trial: measurement.trial,
            frames: measurement.frames,
            observedEvents: events,
            identityStayedStable: measurement.identityStayedStable,
            physicalMouseDownCount: measurement.physicalMouseDownCount,
            physicalMouseUpCount: measurement.physicalMouseUpCount,
            timedOut: measurement.timedOut
        )
        let evaluation =
            replayedMeasurement.map(GestureCalibrationTrialEvaluator.evaluate)
            ?? .retry(.invalidGeometry)
        return ReplayedTrial(
            kind: measurement.trial.kind,
            evaluation: evaluation,
            events: events,
            overflowed: overflowed,
            commit: commit
        )
    }

    /// Rebuilds each contact from its stored centroid offset and landing slot so
    /// per-finger movement, staggered landing, and identity continuity match the
    /// live capture. Frames without attributed contacts use an even ring.
    static func samples(for frame: CalibrationFrameMetric) -> [TouchSample] {
        guard (1...5).contains(frame.contactCount) else { return [] }
        if GestureCalibrationGeometry.hasAttributedContacts(frame) {
            return frame.contacts.map { contact in
                TouchSample(
                    identifier: Int32(contact.slot + 1),
                    x: frame.centroidX + contact.x,
                    y: frame.centroidY + contact.y
                )
            }
        }
        let count = frame.contactCount
        let radius = min(max(frame.contactSpread * 0.5, 0.01), 0.20)
        return (0..<count).map { index in
            let angle = (Double(index) / Double(count)) * 2 * Double.pi
            return TouchSample(
                identifier: Int32(index + 1),
                x: frame.centroidX + cos(angle) * radius,
                y: frame.centroidY + sin(angle) * radius
            )
        }
    }
}

private extension GestureRecognitionEvent {
    var isAxisCommit: Bool {
        switch self {
        case .verticalChanged, .horizontalBegan: true
        case .discrete, .verticalEnded, .verticalCancelled, .horizontalChanged,
            .horizontalEnded, .horizontalCancelled:
            false
        }
    }
}

private struct ReplayedTrial {
    let kind: GestureCalibrationTrialKind
    let evaluation: GestureCalibrationTrialEvaluation
    let events: [GestureCalibrationObservedEvent]
    let overflowed: Bool
    let commit: GestureCalibrationReplayCommit?

    var isIntentional: Bool {
        kind == .tap || kind == .verticalSweep || kind == .horizontalSweep
    }

    var isNegativeControl: Bool {
        kind.isNegativeControl
    }

    var cancellationCount: Int {
        events.count { observed in
            observed.event == .verticalCancelled || observed.event == .horizontalCancelled
        }
    }
}

private struct ReplayAccumulator {
    var evaluatedTrialCount = 0
    var intentionalTrialCount = 0
    var acceptedIntentionalTrialCount = 0
    var negativeControlCount = 0
    var falsePositiveCount = 0
    var wrongDirectionCount = 0
    var wrongAxisCount = 0
    var duplicateTerminalEventCount = 0
    var eventOverflowCount = 0
    var cancellationCount = 0
    var rejectedIntentionalTrialCount = 0
    var commits: [GestureCalibrationReplayCommit] = []

    mutating func record(_ trial: ReplayedTrial) {
        evaluatedTrialCount += 1
        intentionalTrialCount += trial.isIntentional ? 1 : 0
        negativeControlCount += trial.isNegativeControl ? 1 : 0
        eventOverflowCount += trial.overflowed ? 1 : 0
        cancellationCount += trial.cancellationCount
        if let commit = trial.commit { commits.append(commit) }

        switch trial.evaluation {
        case .accepted:
            acceptedIntentionalTrialCount += trial.isIntentional ? 1 : 0
        case let .retry(reason):
            record(reason)
            rejectedIntentionalTrialCount += trial.isIntentional ? 1 : 0
        }
    }

    var summary: GestureCalibrationReplaySummary {
        GestureCalibrationReplaySummary(
            evaluatedTrialCount: evaluatedTrialCount,
            intentionalTrialCount: intentionalTrialCount,
            acceptedIntentionalTrialCount: acceptedIntentionalTrialCount,
            negativeControlCount: negativeControlCount,
            falsePositiveCount: falsePositiveCount,
            wrongDirectionCount: wrongDirectionCount,
            wrongAxisCount: wrongAxisCount,
            duplicateTerminalEventCount: duplicateTerminalEventCount,
            eventOverflowCount: eventOverflowCount,
            cancellationCount: cancellationCount,
            rejectedIntentionalTrialCount: rejectedIntentionalTrialCount,
            commits: commits
        )
    }

    private mutating func record(_ reason: GestureCalibrationRetryReason) {
        switch reason {
        case .falsePositive: falsePositiveCount += 1
        case .wrongDirection: wrongDirectionCount += 1
        case .wrongAxis: wrongAxisCount += 1
        case .duplicateTerminalEvent: duplicateTerminalEventCount += 1
        case .insufficientFrames, .insufficientAcceptedTrials, .wrongFingerCount,
            .identityChanged, .invalidGeometry, .timedOut, .captureOverflow,
            .releaseMissing, .excessiveMovement, .insufficientMovement, .clickMismatch,
            .missingRecognitionEvents, .candidateRegressed, .attemptLimitReached:
            break
        }
    }
}
