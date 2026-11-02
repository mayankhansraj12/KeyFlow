import Foundation
import KeyFlowCore

extension CompoundGestureBuilderModel {
    var selectedSources: [CustomGestureDefinition] {
        selectedSourceIDs.prefix(stageCount).compactMap { id in
            sources.first { $0.id == id }
        }
    }

    func selectedSource(at index: Int) -> CustomGestureDefinition? {
        guard selectedSourceIDs.indices.contains(index), let id = selectedSourceIDs[index] else { return nil }
        return sources.first { $0.id == id }
    }

    var nextExpectation: SavedGestureTestExpectation? {
        guard stage == .qualifying else { return nil }
        if positivePassCount < CompoundGestureComposer.requiredPositiveTestCount {
            return .shouldMatch
        }
        if negativePassCount < CompoundGestureComposer.requiredNegativeTestCount {
            return .shouldNotMatch
        }
        return nil
    }

    var positivePassCount: Int {
        attempts.filter { $0.expectation == .shouldMatch && $0.passed }.count
    }

    var negativePassCount: Int {
        attempts.filter { $0.expectation == .shouldNotMatch && $0.passed }.count
    }

    var canCompose: Bool {
        selectedSources.count == stageCount
            && !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var accessibilityDescription: String {
        guard let snapshot, snapshot.phase == .active else { return statusMessage }
        return "\(snapshot.contacts.count) contacts. \(liveState), \(Int(liveProgress * 100)) percent."
    }

    var instructionForNextTest: String {
        nextExpectation == .shouldMatch
            ? "Perform the complete sequence without lifting between stages."
            : "Perform a similar movement that should not trigger the sequence."
    }

    var nextUserOrder: Int {
        min((appModel.gestureSettings.customGestures.map(\.userOrder).max() ?? -1) + 1, 10_000)
    }

    func compositionMessage(for error: Error) -> String {
        switch error {
        case CompoundGestureCompositionError.invalidStageCount:
            "Choose two or three stages."
        case let CompoundGestureCompositionError.sourceMustBeSingleStage(index):
            "Stage \(index + 1) must be a single qualified gesture."
        case let CompoundGestureCompositionError.sourceNotQualified(index):
            "Stage \(index + 1) must be qualified first."
        case CompoundGestureCompositionError.inconsistentFingerRange:
            "Every stage must use the same finger count."
        case CompoundGestureCompositionError.invalidComposition:
            "This stage order cannot run without lifting. Choose another order."
        default:
            "The sequence could not be composed safely."
        }
    }

    /// The draft's recognizer, compiled without an action or qualification.
    var compiledCandidate: CompiledGesture? {
        draft.flatMap { CustomGestureCompiler.compileRecognition(of: $0) }
    }

    var existingGestures: [CompiledGesture] {
        RuntimeSnapshot(configuration: appModel.currentConfiguration())
            .compiledCustomGestures.snapshot.gestures
    }

    /// The message for a conflict that would block qualification, checked
    /// when the sequence is composed rather than after its live attempts.
    func blockingConflictMessage(for definition: CustomGestureDefinition) -> String? {
        guard let candidate = CustomGestureCompiler.compileRecognition(of: definition) else {
            return "The sequence could not be compiled safely."
        }
        let report = GestureConflictAnalyzer.analyze(
            candidate,
            customGestures: existingGestures,
            reservations: appModel.gestureStudioReservations
        )
        guard report.outcome >= .needsChange,
            let conflict = report.conflicts.first(where: { $0.severity >= .needsChange })
        else { return nil }
        return "\(conflict.title): \(conflict.explanation) \(conflict.suggestion)"
    }
}
