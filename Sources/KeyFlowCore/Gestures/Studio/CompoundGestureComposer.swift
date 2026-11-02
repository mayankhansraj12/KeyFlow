import Foundation

public enum CompoundGestureCompositionError: Error, Equatable, Sendable {
    case invalidStageCount
    case sourceMustBeSingleStage(index: Int)
    case sourceNotQualified(index: Int)
    case inconsistentFingerRange
    case invalidComposition([CustomGestureValidationIssue])
}

public enum CompoundGestureComposer {
    public static let requiredPositiveTestCount = 5
    public static let requiredNegativeTestCount = 3

    public static func compose(
        displayName: String,
        sources: [CustomGestureDefinition],
        userOrder: Int = 0
    ) throws -> CustomGestureDefinition {
        guard (2...CustomGestureDefinition.maximumStageCount).contains(sources.count) else {
            throw CompoundGestureCompositionError.invalidStageCount
        }
        for (index, source) in sources.enumerated() {
            guard source.stages.count == 1 else {
                throw CompoundGestureCompositionError.sourceMustBeSingleStage(index: index)
            }
            guard source.isQualifiedForCurrentRecognizer else {
                throw CompoundGestureCompositionError.sourceNotQualified(index: index)
            }
        }
        guard let fingerRange = sources.first?.fingerRange,
            sources.allSatisfy({ $0.fingerRange == fingerRange })
        else {
            throw CompoundGestureCompositionError.inconsistentFingerRange
        }
        let definition = CustomGestureDefinition(
            isEnabled: false,
            displayName: displayName,
            fingerRange: fingerRange,
            stages: sources.compactMap(\.stages.first),
            activation: .staged,
            coexistence: .lateSuppression,
            action: nil,
            qualification: CustomGestureQualification(state: .needsRetest),
            userOrder: min(max(userOrder, 0), 10_000)
        )
        let issues = CustomGestureValidator.validate(definition)
        guard issues.isEmpty else {
            throw CompoundGestureCompositionError.invalidComposition(issues)
        }
        return definition
    }

    public static func qualify(
        _ definition: CustomGestureDefinition,
        positivePassCount: Int,
        negativePassCount: Int,
        conflictReport: GestureConflictReport,
        qualifiedAt: Date = .now
    ) -> CustomGestureDefinition? {
        guard definition.activation == .staged,
            positivePassCount >= requiredPositiveTestCount,
            negativePassCount >= requiredNegativeTestCount,
            conflictReport.outcome < .needsChange
        else { return nil }
        var qualified = definition
        qualified.qualification = CustomGestureQualification(
            state: .qualified,
            testedSampleCount: positivePassCount + negativePassCount,
            qualifiedAt: qualifiedAt
        )
        return qualified
    }
}
