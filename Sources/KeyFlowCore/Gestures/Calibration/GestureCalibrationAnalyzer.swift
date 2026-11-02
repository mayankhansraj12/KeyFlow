import Foundation

public struct GestureCalibrationRequirements: Equatable, Sendable {
    public let minimumAcceptedAttempts: [GestureCalibrationTrialKind: Int]

    public init(
        minimumAcceptedAttempts: [GestureCalibrationTrialKind: Int] = Dictionary(
            uniqueKeysWithValues: GestureCalibrationTrialKind.allCases.map { ($0, 1) }
        )
    ) {
        self.minimumAcceptedAttempts = minimumAcceptedAttempts.mapValues { max($0, 0) }
    }
}

public enum GestureCalibrationQuality: String, Codable, Equatable, Sendable {
    case good
    case acceptable
    case defaultRecommended
}

/// How a candidate changes recognition relative to production defaults.
public enum GestureCalibrationResponsiveness: Equatable, Sendable {
    case productionDefaults
    case moreResponsive
    case moreDeliberate
    case mixed

    public init(thresholds: GestureRecognitionThresholds) {
        let defaults = GestureRecognitionThresholds.productionDefault
        // Positive entries make recognition easier to trigger, negative harder.
        let changes: [Double] = [
            defaults.verticalActivationDistance - thresholds.verticalActivationDistance,
            defaults.horizontalActivationDistance - thresholds.horizontalActivationDistance,
            defaults.axisDominanceRatio - thresholds.axisDominanceRatio,
            defaults.horizontalUpdateDistance - thresholds.horizontalUpdateDistance,
            defaults.verticalDeltaNoiseFloor - thresholds.verticalDeltaNoiseFloor,
            thresholds.tapMaximumDuration - defaults.tapMaximumDuration,
            thresholds.tapMaximumMovement - defaults.tapMaximumMovement,
        ]
        let easier = changes.contains { $0 > 0 }
        let harder = changes.contains { $0 < 0 }
        self =
            switch (easier, harder) {
            case (false, false): .productionDefaults
            case (true, false): .moreResponsive
            case (false, true): .moreDeliberate
            case (true, true): .mixed
            }
    }
}

public struct GestureCalibrationCandidate: Equatable, Sendable {
    public let thresholds: GestureRecognitionThresholds
    public let quality: GestureCalibrationQuality
    public let comparison: GestureCalibrationReplayComparison
    public let acceptedTrialCount: Int
    public let completedTrialKinds: [GestureCalibrationTrialKind]

    public var responsiveness: GestureCalibrationResponsiveness {
        GestureCalibrationResponsiveness(thresholds: thresholds)
    }
}

public enum GestureCalibrationAnalysisResult: Equatable, Sendable {
    case ready(GestureCalibrationCandidate)
    case needsRetry(GestureCalibrationRetryReason)
}

public enum GestureCalibrationAnalyzer {
    public static func analyze(
        measurements: [GestureCalibrationMeasurement],
        requirements: GestureCalibrationRequirements = .init()
    ) -> GestureCalibrationAnalysisResult {
        let accepted: [GestureCalibrationMeasurement]
        switch validate(measurements, requirements: requirements) {
        case let .failure(reason): return .needsRetry(reason)
        case let .success(validated): accepted = validated
        }

        let baseline = GestureCalibrationReplay.evaluate(
            measurements: accepted,
            thresholds: .productionDefault
        )
        var firstRejection: GestureCalibrationRetryReason?
        for thresholds in GestureCalibrationThresholdDerivation.candidates(from: accepted) {
            let comparison = GestureCalibrationReplayComparison(
                productionDefault: baseline,
                candidate: thresholds == .productionDefault
                    ? baseline
                    : GestureCalibrationReplay.evaluate(measurements: accepted, thresholds: thresholds)
            )
            guard comparison.candidate.isQualified, comparison.candidateIsNoWorse else {
                firstRejection = firstRejection ?? rejectionReason(for: comparison)
                continue
            }
            return .ready(
                GestureCalibrationCandidate(
                    thresholds: thresholds,
                    quality: quality(for: thresholds, comparison: comparison),
                    comparison: comparison,
                    acceptedTrialCount: accepted.count,
                    completedTrialKinds: GestureCalibrationTrialKind.allCases.filter { kind in
                        accepted.contains { $0.trial.kind == kind }
                    }
                )
            )
        }
        return .needsRetry(firstRejection ?? .candidateRegressed)
    }

    private static func validate(
        _ measurements: [GestureCalibrationMeasurement],
        requirements: GestureCalibrationRequirements
    ) -> Result<[GestureCalibrationMeasurement], GestureCalibrationRetryReason> {
        var accepted: [GestureCalibrationMeasurement] = []
        accepted.reserveCapacity(measurements.count)

        for measurement in measurements {
            switch GestureCalibrationTrialEvaluator.evaluate(measurement) {
            case .accepted:
                accepted.append(measurement)
            case .retry(.falsePositive) where measurement.trial.kind.isNegativeControl:
                // The labelled negative trial is still useful: replay decides whether
                // the candidate eliminates the current recognizer's false commit.
                accepted.append(measurement)
            case let .retry(reason):
                return .failure(reason)
            }
        }

        for kind in GestureCalibrationTrialKind.allCases {
            let minimum = requirements.minimumAcceptedAttempts[kind] ?? 0
            let actual = accepted.count { $0.trial.kind == kind }
            guard actual >= minimum else {
                return .failure(
                    .insufficientAcceptedTrials(kind: kind, minimum: minimum, actual: actual)
                )
            }
        }
        return .success(accepted)
    }

    private static func rejectionReason(
        for comparison: GestureCalibrationReplayComparison
    ) -> GestureCalibrationRetryReason {
        let summary = comparison.candidate
        guard !summary.isQualified else { return .candidateRegressed }
        if summary.falsePositiveCount > 0 { return .falsePositive }
        if summary.wrongAxisCount > 0 { return .wrongAxis }
        if summary.wrongDirectionCount > 0 { return .wrongDirection }
        if summary.duplicateTerminalEventCount > 0 || summary.eventOverflowCount > 0 {
            return .duplicateTerminalEvent
        }
        return .candidateRegressed
    }

    private static func quality(
        for thresholds: GestureRecognitionThresholds,
        comparison: GestureCalibrationReplayComparison
    ) -> GestureCalibrationQuality {
        if thresholds == .productionDefault { return .defaultRecommended }
        if comparison.improvesReliability { return .good }
        if let candidateLatency = comparison.candidate.medianCommitLatency,
            let defaultLatency = comparison.productionDefault.medianCommitLatency,
            candidateLatency < defaultLatency * 0.90
        {
            return .good
        }
        return .acceptable
    }
}
