import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Compound gesture composition")
struct CompoundGestureComposerTests {
    @Test("Two or three qualified stages compose as an unassigned needs-retest sequence")
    func successfulComposition() throws {
        let hold = source(name: "Hold", primitive: .hold(minimumDuration: 0.3, maximumMovement: 0.03))
        let move = source(
            name: "Move Right",
            primitive: .translation(
                direction: .right,
                activationDistance: 0.06,
                minimumDirectionalAlignment: 0.86
            )
        )
        let sequence = try CompoundGestureComposer.compose(
            displayName: "Hold Then Move",
            sources: [hold, move]
        )

        #expect(sequence.stages.count == 2)
        #expect(sequence.activation == .staged)
        #expect(sequence.qualification.state == .needsRetest)
        #expect(sequence.action == nil)
        #expect(!sequence.isEnabled)
    }

    @Test("Composition rejects unqualified, mixed-finger, nested, and impossible stage orders")
    func invalidComposition() throws {
        let hold = source(name: "Hold", primitive: .hold(minimumDuration: 0.3, maximumMovement: 0.03))
        var draft = source(
            name: "Draft",
            primitive: .translation(direction: .right, activationDistance: 0.05, minimumDirectionalAlignment: 0.85))
        draft.qualification = .draft
        #expect(throws: CompoundGestureCompositionError.sourceNotQualified(index: 1)) {
            try CompoundGestureComposer.compose(displayName: "Invalid", sources: [hold, draft])
        }

        var fiveFinger = source(
            name: "Five",
            primitive: .translation(direction: .right, activationDistance: 0.05, minimumDirectionalAlignment: 0.85))
        fiveFinger.fingerRange = CustomGestureFingerRange(minimum: 5, maximum: 5)
        #expect(throws: CompoundGestureCompositionError.inconsistentFingerRange) {
            try CompoundGestureComposer.compose(displayName: "Invalid", sources: [hold, fiveFinger])
        }

        let tap = source(name: "Tap", primitive: .tap(maximumMovement: 0.03))
        #expect(throws: (any Error).self) {
            try CompoundGestureComposer.compose(displayName: "Invalid", sources: [tap, hold])
        }

        var nested = hold
        nested.stages.append(moveStage())
        nested.activation = .staged
        #expect(throws: CompoundGestureCompositionError.sourceMustBeSingleStage(index: 0)) {
            try CompoundGestureComposer.compose(displayName: "Invalid", sources: [nested, hold])
        }
    }

    @Test("Qualification requires the full evidence set and a non-blocking conflict result")
    func qualificationGate() throws {
        let definition = try CompoundGestureComposer.compose(
            displayName: "Hold Then Move",
            sources: [
                source(name: "Hold", primitive: .hold(minimumDuration: 0.3, maximumMovement: 0.03)),
                source(
                    name: "Move",
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.05,
                        minimumDirectionalAlignment: 0.85
                    )
                ),
            ]
        )
        let clear = GestureConflictReport(conflicts: [])

        #expect(
            CompoundGestureComposer.qualify(
                definition,
                positivePassCount: 4,
                negativePassCount: 3,
                conflictReport: clear
            ) == nil
        )
        let qualified = CompoundGestureComposer.qualify(
            definition,
            positivePassCount: 5,
            negativePassCount: 3,
            conflictReport: clear,
            qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        #expect(qualified?.qualification.state == .qualified)
        #expect(qualified?.qualification.testedSampleCount == 8)
    }

    private func source(
        name: String,
        primitive: CustomGesturePrimitive
    ) -> CustomGestureDefinition {
        CustomGestureDefinition(
            displayName: name,
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [CustomGestureStage(primitive: primitive)],
            qualification: CustomGestureQualification(
                state: .qualified,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        )
    }

    private func moveStage() -> CustomGestureStage {
        CustomGestureStage(
            primitive: .translation(
                direction: .right,
                activationDistance: 0.05,
                minimumDirectionalAlignment: 0.85
            )
        )
    }
}
