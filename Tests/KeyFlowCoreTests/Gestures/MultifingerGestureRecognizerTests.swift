import Testing

@testable import KeyFlowCore

@Suite("Multifinger gesture recognizer")
struct MultifingerGestureRecognizerTests {
    @Test("Raw four-finger recognizer detects tap and vertical swipes")
    func rawFourFingerRecognition() {
        let start = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.3)
        }

        var tapRecognizer = MultifingerGestureRecognizer()
        #expect(tapRecognizer.process(points: start, timestamp: 1.0).isEmpty)
        #expect(tapRecognizer.process(points: [], timestamp: 1.2) == [.discrete(.fourFingerTap)])

        var upRecognizer = MultifingerGestureRecognizer()
        #expect(upRecognizer.process(points: start, timestamp: 2.0).isEmpty)
        let movedUp = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.12)
        }
        let upEvents = upRecognizer.process(points: movedUp, timestamp: 2.2)
        guard case let .verticalChanged(fingerCount, deltaY) = upEvents.first else {
            Issue.record("Expected a continuous vertical update")
            return
        }
        #expect(fingerCount == 4)
        #expect(deltaY > 0.11)
        let movedFurtherUp = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.18)
        }
        #expect(!upRecognizer.process(points: movedFurtherUp, timestamp: 2.3).isEmpty)
        #expect(upRecognizer.process(points: [], timestamp: 2.4) == [.verticalEnded])

        var downRecognizer = MultifingerGestureRecognizer()
        #expect(downRecognizer.process(points: start, timestamp: 3.0).isEmpty)
        let movedDown = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y - 0.12)
        }
        guard
            case let .verticalChanged(downFingerCount, downDeltaY) = downRecognizer.process(
                points: movedDown,
                timestamp: 3.2
            ).first
        else {
            Issue.record("Expected a continuous downward update")
            return
        }
        #expect(downFingerCount == 4)
        #expect(downDeltaY < -0.11)
    }

    @Test("Raw recognizer distinguishes three-, four-, and five-finger taps")
    func multifingerTapRecognition() {
        for (fingerCount, expected) in [
            (3, TriggerKind.threeFingerTap),
            (4, TriggerKind.fourFingerTap),
            (5, TriggerKind.fiveFingerTap),
        ] {
            let touches = (0..<fingerCount).map {
                TouchSample(identifier: Int32($0), x: 0.15 + Double($0) * 0.1, y: 0.4)
            }
            var recognizer = MultifingerGestureRecognizer()
            #expect(recognizer.process(points: touches, timestamp: 1).isEmpty)
            #expect(recognizer.process(points: [], timestamp: 1.2) == [.discrete(expected)])
        }
    }

    @Test("Volume response milliseconds delay only vertical commitment")
    func volumeResponseDelay() {
        let start = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.3)
        }
        let firstMove = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.02)
        }
        let laterMove = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.03)
        }

        var immediate = MultifingerGestureRecognizer()
        #expect(immediate.process(points: start, timestamp: 1).isEmpty)
        #expect(
            !immediate.process(
                points: firstMove,
                timestamp: 1.01,
                verticalResponseMilliseconds: 0
            ).isEmpty
        )

        var delayed = MultifingerGestureRecognizer()
        #expect(delayed.process(points: start, timestamp: 2).isEmpty)
        #expect(
            delayed.process(
                points: firstMove,
                timestamp: 2.2,
                verticalResponseMilliseconds: 500
            ).isEmpty
        )
        #expect(
            !delayed.process(
                points: laterMove,
                timestamp: 2.51,
                verticalResponseMilliseconds: 500
            ).isEmpty
        )
    }

    @Test("Recognizer upgrades the candidate while additional fingers are being placed")
    func multifingerCandidateUpgrade() {
        let three = (0..<3).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.4)
        }
        let four = three + [TouchSample(identifier: 3, x: 0.5, y: 0.4)]
        var recognizer = MultifingerGestureRecognizer()

        #expect(recognizer.process(points: three, timestamp: 1).isEmpty)
        #expect(recognizer.process(points: four, timestamp: 1.05).isEmpty)
        #expect(recognizer.process(points: [], timestamp: 1.2) == [.discrete(.fourFingerTap)])
    }

    @Test("Physical click suppresses the tap produced on finger release")
    func physicalClickSuppressesTap() {
        let touches = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.4)
        }
        var recognizer = MultifingerGestureRecognizer()

        #expect(recognizer.process(points: touches, timestamp: 1).isEmpty)
        #expect(recognizer.suppressUntilRelease() == nil)
        #expect(recognizer.process(points: touches, timestamp: 1.1).isEmpty)
        #expect(recognizer.process(points: [], timestamp: 1.2).isEmpty)
    }

    @Test("Raw recognizer does not turn movement or diagonal noise into a tap")
    func rawRecognizerRejectsAmbiguousTap() {
        let start = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.3)
        }
        var recognizer = MultifingerGestureRecognizer()
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)

        let diagonal = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x + 0.06, y: $0.y + 0.06)
        }
        #expect(recognizer.process(points: diagonal, timestamp: 1.2).isEmpty)
        #expect(recognizer.process(points: [], timestamp: 1.3).isEmpty)
    }

    @Test("Vertical gesture streams reversals without requiring release")
    func verticalGestureDirectionReversal() {
        let start = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.3)
        }
        var recognizer = MultifingerGestureRecognizer()
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)

        let up = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.10)
        }
        guard
            case let .verticalChanged(_, upDelta) = recognizer.process(
                points: up,
                timestamp: 1.1
            ).first
        else {
            Issue.record("Expected upward movement")
            return
        }
        #expect(upDelta > 0)

        let reversed = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.04)
        }
        guard
            case let .verticalChanged(_, downDelta) = recognizer.process(
                points: reversed,
                timestamp: 1.2
            ).first
        else {
            Issue.record("Expected reversed movement without lifting")
            return
        }
        #expect(downDelta < 0)
        #expect(recognizer.process(points: [], timestamp: 1.3) == [.verticalEnded])
    }

    @Test("Recognizer rejects contact identity replacement mid-gesture")
    func rawRecognizerRejectsIdentityReplacement() {
        let start = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.3)
        }
        var recognizer = MultifingerGestureRecognizer()
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)

        let replacements = (4..<8).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0 - 4) * 0.1, y: 0.3)
        }
        #expect(recognizer.process(points: replacements, timestamp: 1.1).isEmpty)
        #expect(recognizer.process(points: [], timestamp: 1.2).isEmpty)
    }

    @Test("Raw recognizer cancels when more than five contacts are present")
    func rawRecognizerRejectsExtraContacts() {
        var recognizer = MultifingerGestureRecognizer()
        let sixTouches = (0..<6).map {
            TouchSample(identifier: Int32($0), x: Double($0) / 10, y: 0.5)
        }

        #expect(recognizer.process(points: sixTouches, timestamp: 1).isEmpty)
        #expect(recognizer.process(points: [], timestamp: 1.1).isEmpty)
    }

    @Test("Raw recognizer emits a persistent horizontal gesture lifecycle")
    func horizontalGestureLifecycle() {
        let start = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.3 + Double($0) * 0.1, y: 0.5)
        }
        var recognizer = MultifingerGestureRecognizer()
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)

        let began = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x - 0.08, y: $0.y)
        }
        let beganEvents = recognizer.process(points: began, timestamp: 1.1)
        guard case let .horizontalBegan(translationX, translationY) = beganEvents.first else {
            Issue.record("Expected horizontal begin event")
            return
        }
        #expect(abs(translationX + 0.08) < 0.000_001)
        #expect(abs(translationY) < 0.000_001)

        let changed = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x - 0.16, y: $0.y - 0.11)
        }
        let changedEvents = recognizer.process(points: changed, timestamp: 1.2)
        guard case let .horizontalChanged(changedX, changedY) = changedEvents.first else {
            Issue.record("Expected horizontal change event")
            return
        }
        #expect(abs(changedX + 0.16) < 0.000_001)
        #expect(abs(changedY + 0.11) < 0.000_001)

        let endedEvents = recognizer.process(points: [], timestamp: 1.3)
        guard case let .horizontalEnded(endedX, endedY) = endedEvents.first else {
            Issue.record("Expected horizontal end event")
            return
        }
        #expect(abs(endedX + 0.16) < 0.000_001)
        #expect(abs(endedY + 0.11) < 0.000_001)
    }

    @Test("Horizontal gesture accumulates smooth sub-threshold movement")
    func horizontalGestureAccumulatesSmallFrames() {
        let start = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.3 + Double($0) * 0.1, y: 0.5)
        }
        var recognizer = MultifingerGestureRecognizer()
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)

        let began = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x - 0.06, y: $0.y)
        }
        #expect(recognizer.process(points: began, timestamp: 1.1).count == 1)

        let tinyMove = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x - 0.062, y: $0.y)
        }
        #expect(recognizer.process(points: tinyMove, timestamp: 1.11).isEmpty)

        let accumulatedMove = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x - 0.064, y: $0.y)
        }
        guard
            case let .horizontalChanged(translationX, _) = recognizer.process(
                points: accumulatedMove,
                timestamp: 1.12
            ).first
        else {
            Issue.record("Expected small horizontal samples to accumulate into an update")
            return
        }
        #expect(abs(translationX + 0.064) < 0.000_001)
    }

    @Test("Raw horizontal gesture commits only after every finger is lifted")
    func horizontalGestureWaitsForFullRelease() {
        let start = (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.3 + Double($0) * 0.1, y: 0.5)
        }
        var recognizer = MultifingerGestureRecognizer()
        #expect(recognizer.process(points: start, timestamp: 1).isEmpty)

        let moved = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x - 0.14, y: $0.y)
        }
        #expect(recognizer.process(points: moved, timestamp: 1.1).count == 1)
        #expect(recognizer.process(points: Array(moved.prefix(3)), timestamp: 1.2).isEmpty)
        #expect(recognizer.process(points: Array(moved.prefix(2)), timestamp: 1.3).isEmpty)

        let ended = recognizer.process(points: [], timestamp: 1.4)
        guard case let .horizontalEnded(translationX, translationY) = ended.first else {
            Issue.record("Expected horizontal end only after the final contact lifted")
            return
        }
        #expect(abs(translationX + 0.14) < 0.000_001)
        #expect(abs(translationY) < 0.000_001)
    }
}
