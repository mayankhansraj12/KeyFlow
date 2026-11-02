import Foundation

public enum GestureTestExpectation: Equatable, Sendable {
    case shouldMatch
    case shouldNotMatch
}

public struct GestureTestAttempt: Equatable, Sendable {
    public let exampleID: UUID
    public let expectation: GestureTestExpectation
    /// False when the example could not be replayed at all: it was empty, the
    /// candidate set did not compile, or the full finger count never landed.
    /// Such an attempt proves nothing, so it never passes either way.
    public let wasEvaluated: Bool
    public let didMatch: Bool
    public let wasAmbiguous: Bool
    public let timeToCommit: TimeInterval?
    public let shapeAssessment: GestureShapeMatcher.Assessment?

    public var passed: Bool {
        wasEvaluated
            && !wasAmbiguous
            && (expectation == .shouldMatch ? didMatch : !didMatch)
    }
}

public enum GestureTestLabOutcome: Equatable, Sendable {
    case passed
    case needsMoreExamples(positive: Int, negative: Int)
    case failed
    case ambiguous
    case conflict
}

public struct GestureTestLabReport: Equatable, Sendable {
    public let outcome: GestureTestLabOutcome
    public let attempts: [GestureTestAttempt]
    public let conflictReport: GestureConflictReport
    public let qualification: CustomGestureQualification?
}

public enum GestureTestLabEvaluator {
    public static let requiredPositiveCount = 3
    public static let recommendedSafetyCheckCount = 3

    public static func evaluate(
        candidate: CompiledGesture,
        positiveExamples: [GestureRecordingExample],
        negativeExamples: [GestureRecordingExample],
        competingGestures: [CompiledGesture] = [],
        conflictReport: GestureConflictReport = GestureConflictReport(conflicts: [])
    ) -> GestureTestLabReport {
        let positiveAttempts = positiveExamples.map {
            evaluateAttempt(
                $0,
                expectation: .shouldMatch,
                candidate: candidate,
                competingGestures: competingGestures
            )
        }
        let negativeAttempts = negativeExamples.map {
            evaluateAttempt(
                $0,
                expectation: .shouldNotMatch,
                candidate: candidate,
                competingGestures: competingGestures
            )
        }
        let attempts = positiveAttempts + negativeAttempts
        guard conflictReport.outcome < .needsChange else {
            return report(.conflict, attempts: attempts, conflicts: conflictReport)
        }
        if attempts.contains(where: \.wasAmbiguous) {
            return report(.ambiguous, attempts: attempts, conflicts: conflictReport)
        }
        guard positiveExamples.count >= requiredPositiveCount else {
            return report(
                .needsMoreExamples(
                    positive: positiveExamples.count,
                    negative: negativeExamples.count
                ),
                attempts: attempts,
                conflicts: conflictReport
            )
        }
        guard attempts.allSatisfy(\.passed) else {
            return report(.failed, attempts: attempts, conflicts: conflictReport)
        }
        return GestureTestLabReport(
            outcome: .passed,
            attempts: attempts,
            conflictReport: conflictReport,
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: attempts.count,
                verificationLevel: negativeExamples.count >= recommendedSafetyCheckCount
                    ? .safetyTested : .positiveExamplesOnly,
                qualifiedAt: .now
            )
        )
    }

    public static func evaluateAttempt(
        _ example: GestureRecordingExample,
        expectation: GestureTestExpectation,
        candidate: CompiledGesture,
        competingGestures: [CompiledGesture] = []
    ) -> GestureTestAttempt {
        let gestures = [candidate] + competingGestures.filter { $0.id != candidate.id }
        guard let snapshot = try? CompiledGestureSnapshot(generation: 1, gestures: gestures) else {
            return unevaluatedAttempt(example, expectation: expectation)
        }
        // Like the runtime, arbitration starts once every finger has landed;
        // frames from a staggered landing belong to a smaller contact count.
        var arbiter: GestureArbiter?
        var didMatch = false
        var wasAmbiguous = false
        var timeToCommit: TimeInterval?
        for sample in example.samples {
            if arbiter == nil {
                guard sample.contactCount > 0,
                    sample.placementOrder.count == example.fingerCount
                else { continue }
                arbiter = GestureArbiter(
                    snapshot: snapshot,
                    fingerCount: example.fingerCount,
                    initialZone: sample.initialZone
                )
            }
            guard var activeArbiter = arbiter else { continue }
            let update = activeArbiter.update(sample.featureVector)
            arbiter = activeArbiter
            switch update {
            case let .committed(summary), let .changed(summary), let .ended(summary):
                if summary.id == candidate.id {
                    didMatch = true
                    if timeToCommit == nil { timeToCommit = sample.elapsed }
                }
            case .ambiguous:
                wasAmbiguous = true
            case .possible, .cancelled, .noMatch:
                break
            }
        }
        guard arbiter != nil else { return unevaluatedAttempt(example, expectation: expectation) }
        return GestureTestAttempt(
            exampleID: example.id,
            expectation: expectation,
            wasEvaluated: true,
            didMatch: didMatch,
            wasAmbiguous: wasAmbiguous,
            timeToCommit: timeToCommit,
            shapeAssessment: shapeAssessment(for: example, candidate: candidate)
        )
    }

    private static func unevaluatedAttempt(
        _ example: GestureRecordingExample,
        expectation: GestureTestExpectation
    ) -> GestureTestAttempt {
        GestureTestAttempt(
            exampleID: example.id,
            expectation: expectation,
            wasEvaluated: false,
            didMatch: false,
            wasAmbiguous: false,
            timeToCommit: nil,
            shapeAssessment: nil
        )
    }

    private static func shapeAssessment(
        for example: GestureRecordingExample,
        candidate: CompiledGesture
    ) -> GestureShapeMatcher.Assessment? {
        guard case let .shape(template, _) = candidate.primitive else { return nil }
        return GestureShapeMatcher.assess(
            path: example.fullContactSamples.map(\.centroid),
            template: template
        )
    }

    private static func report(
        _ outcome: GestureTestLabOutcome,
        attempts: [GestureTestAttempt],
        conflicts: GestureConflictReport
    ) -> GestureTestLabReport {
        GestureTestLabReport(
            outcome: outcome,
            attempts: attempts,
            conflictReport: conflicts,
            qualification: nil
        )
    }
}
