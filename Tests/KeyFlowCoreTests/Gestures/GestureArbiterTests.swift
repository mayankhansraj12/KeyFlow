import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Gesture arbitration and conflict analysis")
struct GestureArbiterTests {
    @Test("Compiled snapshots filter and order candidates before a session")
    func snapshotIndexing() throws {
        let generic = try gesture(
            name: "Generic Right",
            fingers: 3...5,
            primitive: rightTranslation(distance: 0.05),
            order: 0
        )
        let specific = try gesture(
            name: "Center Right",
            fingers: 4...4,
            zone: .center,
            primitive: rightTranslation(distance: 0.05),
            order: 1
        )
        let snapshot = try CompiledGestureSnapshot(
            generation: 17,
            gestures: [generic, specific]
        )

        #expect(
            snapshot.candidates(fingerCount: 4, initialZone: .center).map(\.id) == [
                specific.id, generic.id,
            ])
        #expect(
            snapshot.candidates(fingerCount: 3, initialZone: .center).map(\.id) == [
                generic.id
            ])
        #expect(
            snapshot.candidates(fingerCount: 4, initialZone: .upperLeft).map(\.id) == [
                generic.id
            ])
    }

    @Test("A unique committed candidate locks until its terminal release")
    func uniqueWinnerLifecycle() throws {
        let right = try gesture(
            name: "Right",
            primitive: rightTranslation(distance: 0.05)
        )
        let left = try gesture(
            name: "Left",
            primitive: .translation(
                direction: .left,
                activationDistance: 0.05,
                minimumDirectionalAlignment: 0.82,
                maximumDuration: 2
            )
        )
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(generation: 3, gestures: [right, left]),
            fingerCount: 4,
            initialZone: .center
        )
        let vectors = try featureVectors(translations: [(0, 0), (0.08, 0), (-0.02, 0)], release: true)

        #expect(isPossible(arbiter.update(vectors[0])))
        #expect(committedID(arbiter.update(vectors[1])) == right.id)
        #expect(changedID(arbiter.update(vectors[2])) == right.id)
        #expect(endedID(arbiter.update(vectors[3])) == right.id)
    }

    @Test("A committed generic gesture waits for a more specific possible candidate")
    func specificityWaits() throws {
        let generic = try gesture(
            name: "Generic",
            fingers: 3...5,
            primitive: rightTranslation(distance: 0.05)
        )
        let specific = try gesture(
            name: "Specific",
            zone: .center,
            primitive: rightTranslation(distance: 0.1)
        )
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(
                generation: 4,
                gestures: [generic, specific]
            ),
            fingerCount: 4,
            initialZone: .center
        )
        let vectors = try featureVectors(translations: [(0, 0), (0.06, 0), (0.11, 0)])

        _ = arbiter.update(vectors[0])
        #expect(isPossible(arbiter.update(vectors[1])))
        #expect(committedID(arbiter.update(vectors[2])) == specific.id)
    }

    @Test("Materially equal candidates become ambiguous and execute nothing")
    func ambiguityBlocksWinner() throws {
        let first = try gesture(name: "First", primitive: rightTranslation(distance: 0.05))
        let second = try gesture(name: "Second", primitive: rightTranslation(distance: 0.05))
        var arbiter = GestureArbiter(
            snapshot: try CompiledGestureSnapshot(
                generation: 5,
                gestures: [first, second]
            ),
            fingerCount: 4,
            initialZone: .center
        )
        let vectors = try featureVectors(translations: [(0, 0), (0.08, 0)], release: true)

        _ = arbiter.update(vectors[0])
        let update = arbiter.update(vectors[1])
        guard case let .ambiguous(summaries) = update else {
            Issue.record("Expected an ambiguous result")
            return
        }
        #expect(Set(summaries.map(\.id)) == Set([first.id, second.id]))
        #expect(isAmbiguous(arbiter.update(vectors[2])))
    }

    @Test("Static analysis blocks identical custom and fixed ownership")
    func blockedConflicts() throws {
        let gesture = try gesture(name: "Candidate", primitive: rightTranslation(distance: 0.05))
        let duplicate = try CompiledGesture(
            displayName: "Duplicate",
            fingerCountRange: gesture.fingerCountRange,
            primitive: gesture.primitive
        )
        let report = GestureConflictAnalyzer.analyze(
            gesture,
            customGestures: [duplicate],
            reservations: [
                GestureReservation(
                    owner: .keyFlowFixed("Window Switcher"),
                    fingerCount: 4,
                    family: .horizontalTranslation
                )
            ]
        )

        #expect(report.outcome == .blocked)
        #expect(report.conflicts.filter { $0.severity == .blocked }.count == 2)
    }

    @Test("Static analysis distinguishes disjoint directions and zones")
    func qualifiedDisjointDefinitions() throws {
        let right = try gesture(
            name: "Right",
            zone: .centerLeft,
            primitive: rightTranslation(distance: 0.05)
        )
        let left = try gesture(
            name: "Left",
            zone: .centerRight,
            primitive: .translation(
                direction: .left,
                activationDistance: 0.05,
                minimumDirectionalAlignment: 0.82,
                maximumDuration: 2
            )
        )

        let report = GestureConflictAnalyzer.analyze(
            right,
            customGestures: [left],
            reservations: []
        )
        #expect(report.outcome == .qualified)
        #expect(report.conflicts.isEmpty)
    }

    @Test("macOS ownership is a warning while broad custom overlap needs change")
    func warningAndOverlap() throws {
        let broad = try gesture(
            name: "Any Direction",
            primitive: .translation(
                direction: .any,
                activationDistance: 0.05,
                minimumDirectionalAlignment: 0.82,
                maximumDuration: 2
            )
        )
        let right = try gesture(name: "Right", primitive: rightTranslation(distance: 0.08))
        let report = GestureConflictAnalyzer.analyze(
            broad,
            customGestures: [right],
            reservations: [
                GestureReservation(
                    owner: .macOS("Mission Control"),
                    fingerCount: 4,
                    family: .verticalTranslation
                )
            ]
        )

        #expect(report.outcome == .needsChange)
        #expect(report.conflicts.contains { $0.severity == .allowedWithWarning })
        #expect(report.conflicts.contains { $0.severity == .needsChange })
    }

    @Test("Different recognizer families warn without blocking when overlap is not proven")
    func mixedRecognizerWarning() throws {
        let translation = try gesture(
            name: "Move Right",
            primitive: rightTranslation(distance: 0.08)
        )
        let rotation = try gesture(
            name: "Rotate",
            primitive: .rotation(
                direction: .clockwise,
                activationRadians: 0.3,
                maximumDuration: 2
            )
        )

        let report = GestureConflictAnalyzer.analyze(
            translation,
            customGestures: [rotation],
            reservations: []
        )

        #expect(report.outcome == .allowedWithWarning)
        #expect(report.conflicts.first?.title == "Possible interaction")
    }

    @Test("Tap and movement thresholds that cannot intersect are disjoint")
    func disjointTapAndTranslation() throws {
        let tap = try gesture(
            name: "Tap",
            primitive: .tap(maximumDuration: 0.5, maximumMovement: 0.03)
        )
        let movement = try gesture(
            name: "Move",
            primitive: rightTranslation(distance: 0.08)
        )

        let report = GestureConflictAnalyzer.analyze(
            tap,
            customGestures: [movement],
            reservations: []
        )

        #expect(report.conflicts.isEmpty)
    }

    @Test("Editing can ignore an unchanged pre-existing conflict but not a new one")
    func introducedConflictFiltering() {
        let existing = GestureConflict(
            identity: "fixed:Switcher",
            severity: .blocked,
            otherGestureID: nil,
            title: "Used by KeyFlow",
            explanation: "Existing conflict",
            suggestion: "Change it"
        )
        let introduced = GestureConflict(
            identity: "custom:new",
            severity: .needsChange,
            otherGestureID: UUID(),
            title: "Overlapping gesture",
            explanation: "New conflict",
            suggestion: "Change it"
        )
        let report = GestureConflictReport(conflicts: [existing, introduced])
            .introduced(comparedTo: GestureConflictReport(conflicts: [existing]))

        #expect(report.conflicts == [introduced])
    }

    @Test("The maximum candidate set stays within the arbitration hot-path budget")
    func performanceBudgetArbitration() throws {
        let gestures = try (0..<CompiledGestureSnapshot.maximumGestureCount).map { index in
            try gesture(
                name: "Candidate \(index)",
                primitive: rightTranslation(distance: 0.2),
                order: index
            )
        }
        let snapshot = try CompiledGestureSnapshot(generation: 6, gestures: gestures)
        let vector = try featureVectors(translations: [(0, 0), (0.01, 0)])[1]
        var lastUpdate: GestureArbitrationUpdate = .noMatch

        // The budget is 500 ms per 5,000 updates (100 µs each). The same 5,000
        // updates run as ten sessions of 500, and the fastest must fit 50 ms.
        let fastest = fastestWallClockRun(runs: 10) {
            var arbiter = GestureArbiter(snapshot: snapshot, fingerCount: 4, initialZone: .center)
            for _ in 0..<500 {
                lastUpdate = arbiter.update(vector)
            }
        }

        guard case let .possible(summaries) = lastUpdate else {
            Issue.record("Expected candidates to remain possible")
            return
        }
        #expect(summaries.count == GestureArbiter.maximumPublishedCandidateCount)
        #expect(fastest < wallClockBudget(.milliseconds(50)))
    }

    private func gesture(
        name: String,
        fingers: ClosedRange<Int> = 4...4,
        zone: GestureSurfaceZone? = nil,
        primitive: CompiledGesturePrimitive,
        order: Int = 0
    ) throws -> CompiledGesture {
        try CompiledGesture(
            displayName: name,
            fingerCountRange: fingers,
            initialZone: zone,
            primitive: primitive,
            userOrder: order
        )
    }

    private func rightTranslation(distance: Double) -> CompiledGesturePrimitive {
        .translation(
            direction: .right,
            activationDistance: distance,
            minimumDirectionalAlignment: 0.82,
            maximumDuration: 2
        )
    }

    private func featureVectors(
        translations: [(Double, Double)],
        release: Bool = false
    ) throws -> [GestureFeatureVector] {
        var frames = translations.enumerated().map { index, translation in
            (
                Double(index) * 0.1,
                contacts(translation: translation)
            )
        }
        if release { frames.append((Double(frames.count) * 0.1, [])) }
        var sequence: UInt64 = 1
        let first = try GestureFrame(
            sequence: sequence,
            timestamp: frames[0].0,
            contacts: frames[0].1
        )
        var extractor = try GestureFeatureExtractor(initialFrame: first)
        var vectors = [try extractor.update(with: first)]
        for frame in frames.dropFirst() {
            sequence += 1
            vectors.append(
                try extractor.update(
                    with: GestureFrame(
                        sequence: sequence,
                        timestamp: frame.0,
                        contacts: frame.1
                    )
                )
            )
        }
        return vectors
    }

    private func contacts(
        translation: (Double, Double)
    ) -> [GestureFrameContact] {
        (0..<4).map { index in
            GestureFrameContact(
                identifier: Int32(index + 1),
                position: NormalizedPoint(
                    x: 0.47 + Double(index) * 0.02 + translation.0,
                    y: 0.5 + translation.1
                )
            )
        }
    }

    private func isPossible(_ update: GestureArbitrationUpdate) -> Bool {
        if case .possible = update { return true }
        return false
    }

    private func isAmbiguous(_ update: GestureArbitrationUpdate) -> Bool {
        if case .ambiguous = update { return true }
        return false
    }

    private func committedID(_ update: GestureArbitrationUpdate) -> UUID? {
        guard case let .committed(summary) = update else { return nil }
        return summary.id
    }

    private func changedID(_ update: GestureArbitrationUpdate) -> UUID? {
        guard case let .changed(summary) = update else { return nil }
        return summary.id
    }

    private func endedID(_ update: GestureArbitrationUpdate) -> UUID? {
        guard case let .ended(summary) = update else { return nil }
        return summary.id
    }
}
