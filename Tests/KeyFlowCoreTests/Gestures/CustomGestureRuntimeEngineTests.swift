import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Custom gesture normal runtime")
struct CustomGestureRuntimeEngineTests {
    @Test("Empty snapshots preserve a zero-work custom fast path")
    func emptyFastPath() {
        var engine = CustomGestureRuntimeEngine()

        #expect(!engine.isEnabled)
        #expect(engine.process(points: samples(count: 4, x: 0.4), timestamp: 0) == nil)
        #expect(engine.process(points: [], timestamp: 0.1) == nil)
    }

    @Test("A qualified translation commits once and ends on full release")
    func commitAndRelease() throws {
        let gesture = try compiledGesture(name: "Move Right", direction: .right)
        let snapshot = try CompiledGestureSnapshot(generation: 7, gestures: [gesture])
        var engine = CustomGestureRuntimeEngine(snapshot: snapshot)

        let initial = engine.process(points: samples(count: 4, x: 0.4), timestamp: 0)
        let committed = engine.process(points: samples(count: 4, x: 0.5), timestamp: 0.1)
        let changed = engine.process(points: samples(count: 4, x: 0.52), timestamp: 0.15)
        let ended = engine.process(points: [], timestamp: 0.2)

        #expect(initial?.snapshotGeneration == 7)
        #expect(initial?.arbitration.isPossible == true)
        #expect(committed?.arbitration.committedID == gesture.id)
        #expect(committed?.motion?.translation.x ?? 0 > 0.09)
        #expect(committed?.motion?.delta.x ?? 0 > 0.09)
        #expect(changed?.arbitration.committedID == gesture.id)
        #expect(changed?.motion?.delta.x ?? 0 > 0.019)
        #expect(ended?.arbitration.endedID == gesture.id)
    }

    @Test("Explicit one and two-finger custom gestures use the same exact lifecycle")
    func lowContactRuntime() throws {
        for fingerCount in 1...2 {
            let gesture = try compiledGesture(
                name: "\(fingerCount)-Finger Right",
                direction: .right,
                fingerCount: fingerCount
            )
            var engine = CustomGestureRuntimeEngine(
                snapshot: try CompiledGestureSnapshot(
                    generation: UInt64(fingerCount),
                    gestures: [gesture]
                )
            )

            let began = engine.process(
                points: samples(count: fingerCount, x: 0.4),
                timestamp: 0
            )
            let committed = engine.process(
                points: samples(count: fingerCount, x: 0.5),
                timestamp: 0.1
            )
            let ended = engine.process(points: [], timestamp: 0.2)

            #expect(began?.fingerCount == fingerCount)
            #expect(committed?.arbitration.committedID == gesture.id)
            #expect(ended?.arbitration.endedID == gesture.id)
        }
    }

    @Test("Contact placement upgrades before movement and captures one immutable generation")
    func placementUpgradeAndGeneration() throws {
        let fourFinger = try compiledGesture(name: "Four", direction: .right, fingerCount: 4)
        let first = try CompiledGestureSnapshot(generation: 4, gestures: [fourFinger])
        let replacement = try CompiledGestureSnapshot(generation: 5, gestures: [])
        var engine = CustomGestureRuntimeEngine(snapshot: first)

        let three = engine.process(points: samples(count: 3, x: 0.4), timestamp: 0)
        let four = engine.process(points: samples(count: 4, x: 0.4), timestamp: 0.02)
        let committed = engine.process(points: samples(count: 4, x: 0.5), timestamp: 0.1)

        #expect(three?.arbitration.committedID == nil)
        #expect(four?.fingerCount == 4)
        #expect(committed?.snapshotGeneration == 4)
        #expect(committed?.arbitration.committedID == fourFinger.id)
        let cancellation = engine.replaceSnapshot(replacement)
        #expect(cancellation?.snapshotGeneration == 4)
        #expect(engine.snapshot.generation == 5)
        #expect(!engine.isEnabled)
    }

    @Test("Unconfigured contact counts stay on the allocation-free fast path")
    func irrelevantContactCountFastPath() throws {
        let gesture = try compiledGesture(name: "Four", direction: .right, fingerCount: 4)
        let snapshot = try CompiledGestureSnapshot(generation: 6, gestures: [gesture])
        var engine = CustomGestureRuntimeEngine(snapshot: snapshot)

        for frame in 0..<1_000 {
            #expect(
                engine.process(
                    points: samples(count: 1, x: 0.4),
                    timestamp: Double(frame) / 120
                ) == nil
            )
        }
        #expect(engine.process(points: [], timestamp: 9) == nil)

        let began = engine.process(points: samples(count: 4, x: 0.4), timestamp: 10)
        #expect(began?.fingerCount == 4)
    }

    @Test("Unsupported contact upgrades cancel and remain locked until full release")
    func unsupportedContactUpgradeLocksUntilRelease() throws {
        let gesture = try compiledGesture(name: "One", direction: .right, fingerCount: 1)
        let snapshot = try CompiledGestureSnapshot(generation: 7, gestures: [gesture])
        var engine = CustomGestureRuntimeEngine(snapshot: snapshot)

        _ = engine.process(points: samples(count: 1, x: 0.4), timestamp: 0)
        let cancellation = engine.process(points: samples(count: 2, x: 0.4), timestamp: 0.1)
        #expect(cancellation?.arbitration.isCancellation == true)
        #expect(engine.process(points: samples(count: 1, x: 0.5), timestamp: 0.2) == nil)
        #expect(engine.process(points: [], timestamp: 0.3) == nil)
        #expect(engine.process(points: samples(count: 1, x: 0.4), timestamp: 1) != nil)
    }

    @Test("Physical-click events join the active raw-touch session")
    func physicalClickLifecycle() throws {
        let gesture = try CompiledGesture(
            displayName: "Four-Finger Click",
            fingerCountRange: 4...4,
            primitive: .physicalClick(
                maximumDuration: 0.5,
                maximumMovement: 0.04
            )
        )
        let snapshot = try CompiledGestureSnapshot(generation: 8, gestures: [gesture])
        var engine = CustomGestureRuntimeEngine(snapshot: snapshot)

        _ = engine.process(points: samples(count: 4, x: 0.4), timestamp: 1)
        #expect(engine.hasPhysicalClickCandidate(fingerCount: 4))
        let down = engine.processPhysicalClick(
            fingerCount: 4,
            phase: .down,
            timestamp: 1.05
        )
        let up = engine.processPhysicalClick(
            fingerCount: 4,
            phase: .up,
            timestamp: 1.08
        )
        let released = engine.process(points: [], timestamp: 1.1)

        #expect(down?.arbitration.committedID == gesture.id)
        #expect(up?.arbitration.endedID == gesture.id)
        #expect(released?.arbitration.endedID == nil)
    }

    @Test("Ambiguous candidates and invalid identity execute nothing and lock until release")
    func ambiguityAndInvalidIdentity() throws {
        let first = try compiledGesture(name: "First", direction: .right)
        let second = try compiledGesture(name: "Second", direction: .right)
        let snapshot = try CompiledGestureSnapshot(generation: 9, gestures: [first, second])
        var ambiguous = CustomGestureRuntimeEngine(snapshot: snapshot)

        _ = ambiguous.process(points: samples(count: 4, x: 0.4), timestamp: 0)
        let result = ambiguous.process(points: samples(count: 4, x: 0.5), timestamp: 0.1)
        #expect(result?.arbitration.isAmbiguous == true)
        #expect(result?.arbitration.committedID == nil)

        var invalid = CustomGestureRuntimeEngine(snapshot: snapshot)
        _ = invalid.process(points: samples(count: 4, x: 0.4), timestamp: 1)
        var replaced = samples(count: 4, x: 0.5)
        replaced[3] = TouchSample(identifier: 99, x: 0.56, y: 0.5)
        let cancellation = invalid.process(points: replaced, timestamp: 1.1)
        #expect(cancellation?.arbitration.isCancellation == true)
        #expect(invalid.process(points: samples(count: 4, x: 0.6), timestamp: 1.2) == nil)
        _ = invalid.process(points: [], timestamp: 1.3)
        #expect(invalid.process(points: samples(count: 4, x: 0.4), timestamp: 2) != nil)
    }

    @Test("Normal runtime processing remains bounded within its hot-path budget")
    func performanceBudgetCustomRuntime() throws {
        let gesture = try CompiledGesture(
            displayName: "Long Right",
            fingerCountRange: 4...4,
            primitive: .translation(
                direction: .right,
                activationDistance: 1,
                minimumDirectionalAlignment: 0.99,
                maximumDuration: 8
            )
        )
        let snapshot = try CompiledGestureSnapshot(generation: 10, gestures: [gesture])
        let left = samples(count: 4, x: 0.4)
        let right = samples(count: 4, x: 0.400_5)
        var engine = CustomGestureRuntimeEngine(snapshot: snapshot)
        let start = ContinuousClock.now
        var updateCount = 0

        for session in 0..<12 {
            let base = Double(session) * 10
            if engine.process(points: left, timestamp: base) != nil { updateCount += 1 }
            for frame in 1...720 {
                let points = frame.isMultiple(of: 2) ? left : right
                if engine.process(points: points, timestamp: base + Double(frame) / 120) != nil {
                    updateCount += 1
                }
            }
            if engine.process(points: [], timestamp: base + 7) != nil { updateCount += 1 }
        }

        #expect(updateCount == 12 * 722)
        #expect(ContinuousClock.now - start < wallClockBudget(.seconds(1)))
    }

    @Test("Shape and compound definitions complete through the normal runtime engine")
    func shapeAndCompoundRuntime() throws {
        let stages = [
            CompiledGestureStage(
                primitive: .hold(
                    minimumDuration: 0.2,
                    maximumMovement: 0.03,
                    maximumDuration: 1
                )
            ),
            CompiledGestureStage(
                primitive: .translation(
                    direction: .right,
                    activationDistance: 0.06,
                    minimumDirectionalAlignment: 0.86,
                    maximumDuration: 1
                )
            ),
        ]
        let compound = try CompiledGesture(
            displayName: "Hold Then Right",
            fingerCountRange: 4...4,
            stages: stages
        )
        var compoundEngine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 20, gestures: [compound])
        )
        _ = compoundEngine.process(points: samples(count: 4, x: 0.4), timestamp: 0)
        _ = compoundEngine.process(points: samples(count: 4, x: 0.4), timestamp: 0.25)
        let compoundCommit = compoundEngine.process(
            points: samples(count: 4, x: 0.5),
            timestamp: 0.35
        )
        #expect(compoundCommit?.arbitration.committedID == compound.id)

        let path = shapePath()
        let template = try GestureShapeTemplateBuilder.derive(
            examples: [path, path, path],
            isScaleInvariant: true,
            isRotationInvariant: true,
            requiredSimilarity: 0.82
        )
        let shape = try CompiledGesture(
            displayName: "L Shape",
            fingerCountRange: 4...4,
            primitive: .shape(template: template, maximumDuration: 2)
        )
        var shapeEngine = CustomGestureRuntimeEngine(
            snapshot: try CompiledGestureSnapshot(generation: 21, gestures: [shape])
        )
        let rotatedPath = rotate(path, radians: .pi, startAt: NormalizedPoint(x: 0.55, y: 0.55))
        for (index, point) in rotatedPath.enumerated() {
            _ = shapeEngine.process(
                points: samples(count: 4, center: point),
                timestamp: Double(index) * 0.03
            )
        }
        let shapeEnd = shapeEngine.process(points: [], timestamp: 0.8)
        #expect(shapeEnd?.arbitration.endedID == shape.id)
    }

    private func compiledGesture(
        name: String,
        direction: GestureTranslationDirection,
        fingerCount: Int = 4
    ) throws -> CompiledGesture {
        try CompiledGesture(
            displayName: name,
            fingerCountRange: fingerCount...fingerCount,
            primitive: .translation(
                direction: direction,
                activationDistance: 0.06,
                minimumDirectionalAlignment: 0.86,
                maximumDuration: 2
            )
        )
    }

    private func samples(count: Int, x: Double) -> [TouchSample] {
        samples(count: count, center: NormalizedPoint(x: x + 0.025, y: 0.5))
    }

    private func samples(count: Int, center: NormalizedPoint) -> [TouchSample] {
        let offsets = [(-0.03, -0.02), (0.03, -0.02), (-0.03, 0.02), (0.03, 0.02), (0, 0)]
        return (0..<count).map { index in
            TouchSample(
                identifier: Int32(index + 1),
                x: center.x + offsets[index].0,
                y: center.y + offsets[index].1
            )
        }
    }

    private func shapePath() -> [NormalizedPoint] {
        [
            NormalizedPoint(x: 0.35, y: 0.65),
            NormalizedPoint(x: 0.35, y: 0.58),
            NormalizedPoint(x: 0.35, y: 0.51),
            NormalizedPoint(x: 0.35, y: 0.44),
            NormalizedPoint(x: 0.35, y: 0.37),
            NormalizedPoint(x: 0.42, y: 0.37),
            NormalizedPoint(x: 0.49, y: 0.37),
            NormalizedPoint(x: 0.56, y: 0.37),
            NormalizedPoint(x: 0.63, y: 0.37),
        ]
    }

    private func rotate(
        _ points: [NormalizedPoint],
        radians: Double,
        startAt origin: NormalizedPoint
    ) -> [NormalizedPoint] {
        guard let first = points.first else { return [] }
        let cosine = cos(radians)
        let sine = sin(radians)
        return points.map { point in
            let x = point.x - first.x
            let y = point.y - first.y
            return NormalizedPoint(
                x: origin.x + x * cosine - y * sine,
                y: origin.y + x * sine + y * cosine
            )
        }
    }
}

private extension GestureArbitrationUpdate {
    var committedID: UUID? {
        switch self {
        case let .committed(summary), let .changed(summary): summary.id
        default: nil
        }
    }

    var endedID: UUID? {
        if case let .ended(summary) = self { return summary.id }
        return nil
    }

    var isPossible: Bool {
        if case .possible = self { return true }
        return false
    }

    var isAmbiguous: Bool {
        if case .ambiguous = self { return true }
        return false
    }

    var isCancellation: Bool {
        if case .cancelled = self { return true }
        return false
    }
}
