import Testing

@testable import KeyFlowCore

@Suite("Fixed recognizer regressions")
struct FixedRecognizerRegressionTests {
    @Test("A tap with small drift stays a tap when no axis consumer exists for its count")
    func driftedTapWithoutConsumerStaysTap() {
        // 0.008 of vertical drift is past the 0.006 vertical activation distance.
        let start = touches(count: 3)
        let drifted = shifted(start, dy: 0.008)

        var unrestricted = MultifingerGestureRecognizer()
        #expect(unrestricted.process(points: start, timestamp: 1).isEmpty)
        #expect(unrestricted.process(points: drifted, timestamp: 1.1).count == 1)
        #expect(unrestricted.process(points: [], timestamp: 1.2) == [.verticalEnded])

        let muteOnly = ContinuousGestureConsumers(mappedTriggers: [TriggerKind.threeFingerTap])
        var recognizer = MultifingerGestureRecognizer(continuousConsumers: muteOnly)
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(recognizer.process(points: drifted, timestamp: 1.1).isEmpty)
        #expect(recognizer.process(points: [], timestamp: 1.2) == [.discrete(.threeFingerTap)])
    }

    @Test("Four-finger taps survive horizontal drift without a switcher, but not with one")
    func horizontalDriftRespectsSwitcherConsumer() {
        let start = touches(count: 4)
        let drifted = shifted(start, dx: 0.01)

        var withoutSwitcher = MultifingerGestureRecognizer(
            continuousConsumers: .init(mappedTriggers: [TriggerKind.fourFingerTap, .fourFingerSwipeUp])
        )
        #expect(withoutSwitcher.process(points: start, timestamp: 1).isEmpty)
        #expect(withoutSwitcher.process(points: drifted, timestamp: 1.1).isEmpty)
        #expect(withoutSwitcher.process(points: [], timestamp: 1.2) == [.discrete(.fourFingerTap)])

        var withSwitcher = MultifingerGestureRecognizer(
            continuousConsumers: .init(mappedTriggers: [TriggerKind.fourFingerTap, .fourFingerHorizontalSwipe])
        )
        #expect(withSwitcher.process(points: start, timestamp: 1).isEmpty)
        guard case .horizontalBegan = withSwitcher.process(points: drifted, timestamp: 1.1).first else {
            Issue.record("Expected the switcher consumer to commit the horizontal axis")
            return
        }
    }

    @Test("Vertical commitment follows the configured consumers and updates take effect")
    func verticalConsumersAreConfigurable() {
        let start = touches(count: 4)
        let swiped = shifted(start, dy: 0.08)
        var recognizer = MultifingerGestureRecognizer(
            continuousConsumers: .init(verticalFingerCounts: [5], horizontalFingerCounts: [])
        )
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(recognizer.process(points: swiped, timestamp: 1.1).isEmpty)
        #expect(recognizer.process(points: [], timestamp: 1.2).isEmpty)

        recognizer.setContinuousConsumers(.init(mappedTriggers: [TriggerKind.fourFingerSwipeDown]))
        #expect(recognizer.continuousConsumers.verticalFingerCounts == [4])
        #expect(recognizer.process(points: start, timestamp: 2).isEmpty)
        guard
            case let .verticalChanged(fingerCount, deltaY) = recognizer.process(points: swiped, timestamp: 2.1).first
        else {
            Issue.record("Expected a vertical update once four fingers have a consumer")
            return
        }
        #expect(fingerCount == 4)
        #expect(abs(deltaY - 0.08) < 0.000_001)
    }

    @Test("Consumers derive from mapped triggers and stay within supported counts")
    func consumersFromTriggers() {
        let consumers = ContinuousGestureConsumers(
            mappedTriggers: [
                TriggerKind.fiveFingerSwipeUp, .fourFingerHorizontalSwipe, .threeFingerTap, .fourFingerClick,
            ]
        )
        #expect(consumers.verticalFingerCounts == [5])
        #expect(consumers.horizontalFingerCounts == [4])
        #expect(ContinuousGestureConsumers(mappedTriggers: [TriggerKind]()).verticalFingerCounts.isEmpty)

        let bounded = ContinuousGestureConsumers(
            verticalFingerCounts: [1, 2, 3, 9],
            horizontalFingerCounts: [3, 4, 5]
        )
        #expect(bounded.verticalFingerCounts == [3])
        #expect(bounded.horizontalFingerCounts == [4])
        #expect(ContinuousGestureConsumers.all.verticalFingerCounts == [3, 4, 5])
        #expect(ContinuousGestureConsumers.all.horizontalFingerCounts == [4])
    }

    @Test("The engine adapter forwards consumers to the fixed recognizer")
    func adapterForwardsConsumers() {
        let start = touches(count: 3)
        var adapter = GestureEngineCompatibilityAdapter()
        adapter.setContinuousConsumers(.init(mappedTriggers: [TriggerKind.threeFingerTap]))

        #expect(adapter.process(points: start, timestamp: 1).isEmpty)
        #expect(adapter.process(points: shifted(start, dy: 0.008), timestamp: 1.1).isEmpty)
        #expect(adapter.process(points: [], timestamp: 1.2) == [.discrete(.threeFingerTap)])
    }

    @Test("Slow vertical slides below the per-frame noise floor still accumulate into updates")
    func slowVerticalSlideAccumulates() {
        let start = touches(count: 4)
        var recognizer = MultifingerGestureRecognizer()
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(recognizer.process(points: shifted(start, dy: 0.01), timestamp: 1.05).count == 1)

        // Ten frames of 0.0006 each: every frame is below the 0.001 noise floor.
        var deltas: [Double] = []
        for step in 1...10 {
            let frame = shifted(start, dy: 0.01 + Double(step) * 0.0006)
            for event in recognizer.process(points: frame, timestamp: 1.05 + Double(step) * 0.01) {
                guard case let .verticalChanged(_, deltaY) = event else { continue }
                deltas.append(deltaY)
            }
        }

        #expect(deltas.count == 5)
        #expect(deltas.allSatisfy { $0 >= GestureRecognitionThresholds.productionDefault.verticalDeltaNoiseFloor })
        #expect(abs(deltas.reduce(0, +) - 0.006) < 0.000_001)
        #expect(recognizer.process(points: [], timestamp: 2) == [.verticalEnded])
    }

    private func touches(count: Int) -> [TouchSample] {
        (0..<count).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.4)
        }
    }

    private func shifted(_ samples: [TouchSample], dx: Double = 0, dy: Double = 0) -> [TouchSample] {
        samples.map { TouchSample(identifier: $0.identifier, x: $0.x + dx, y: $0.y + dy) }
    }
}
