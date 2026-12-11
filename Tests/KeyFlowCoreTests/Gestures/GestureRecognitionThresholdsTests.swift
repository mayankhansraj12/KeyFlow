import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Gesture recognition thresholds")
struct GestureRecognitionThresholdsTests {
    @Test("Production thresholds exactly preserve the established recognizer constants")
    func productionDefaults() {
        let thresholds = GestureRecognitionThresholds.productionDefault

        #expect(thresholds.contactUpgradeMaximumMovement == 0.025)
        #expect(thresholds.horizontalActivationDistance == 0.008)
        #expect(thresholds.verticalActivationDistance == 0.006)
        #expect(thresholds.axisDominanceRatio == 1.25)
        #expect(thresholds.horizontalUpdateDistance == 0.003)
        #expect(thresholds.verticalDeltaNoiseFloor == 0.001)
        #expect(thresholds.tapMaximumDuration == 0.55)
        #expect(thresholds.tapMaximumMovement == 0.05)
    }

    @Test("Threshold initialization clamps finite values and replaces non-finite values")
    func initializationSanitizesValues() {
        let thresholds = GestureRecognitionThresholds(
            contactUpgradeMaximumMovement: -1,
            horizontalActivationDistance: 1,
            verticalActivationDistance: .nan,
            axisDominanceRatio: .infinity,
            horizontalUpdateDistance: -1,
            verticalDeltaNoiseFloor: 1,
            tapMaximumDuration: 0.1,
            tapMaximumMovement: 1
        )

        #expect(thresholds.contactUpgradeMaximumMovement == 0.010)
        #expect(thresholds.horizontalActivationDistance == 0.025)
        #expect(thresholds.verticalActivationDistance == 0.006)
        #expect(thresholds.axisDominanceRatio == 1.25)
        #expect(thresholds.horizontalUpdateDistance == 0.002)
        #expect(thresholds.verticalDeltaNoiseFloor == 0.004)
        #expect(thresholds.tapMaximumDuration == 0.30)
        #expect(thresholds.tapMaximumMovement == 0.050)
    }

    @Test("Threshold decoding supplies defaults, clamps unsafe values, and round-trips")
    func codableSafety() throws {
        let decoder = JSONDecoder()
        let defaults = try decoder.decode(GestureRecognitionThresholds.self, from: Data("{}".utf8))
        #expect(defaults == .productionDefault)

        let clamped = try decoder.decode(
            GestureRecognitionThresholds.self,
            from: Data(
                """
                {
                  "contactUpgradeMaximumMovement": -100,
                  "horizontalActivationDistance": 100,
                  "verticalActivationDistance": -100,
                  "axisDominanceRatio": 100,
                  "horizontalUpdateDistance": 100,
                  "verticalDeltaNoiseFloor": -100,
                  "tapMaximumDuration": 100,
                  "tapMaximumMovement": -100
                }
                """.utf8
            )
        )
        #expect(clamped.contactUpgradeMaximumMovement == 0.010)
        #expect(clamped.horizontalActivationDistance == 0.025)
        #expect(clamped.verticalActivationDistance == 0.004)
        #expect(clamped.axisDominanceRatio == 2.00)
        #expect(clamped.horizontalUpdateDistance == 0.008)
        #expect(clamped.verticalDeltaNoiseFloor == 0.0005)
        #expect(clamped.tapMaximumDuration == 0.70)
        #expect(clamped.tapMaximumMovement == 0.015)

        let encoded = try JSONEncoder().encode(clamped)
        #expect(try decoder.decode(GestureRecognitionThresholds.self, from: encoded) == clamped)
    }

    @Test("Horizontal activation distance changes only horizontal commitment")
    func horizontalActivationDistance() {
        let start = fourTouches()
        let moved = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x + 0.01, y: $0.y)
        }

        var defaultRecognizer = MultifingerGestureRecognizer()
        #expect(defaultRecognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(defaultRecognizer.process(points: moved, timestamp: 1.1).first != nil)

        var deliberateRecognizer = MultifingerGestureRecognizer(
            thresholds: GestureRecognitionThresholds(horizontalActivationDistance: 0.02)
        )
        #expect(deliberateRecognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(deliberateRecognizer.process(points: moved, timestamp: 1.1).isEmpty)
    }

    @Test("Vertical activation distance changes only vertical commitment")
    func verticalActivationDistance() {
        let start = fourTouches()
        let moved = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.01)
        }

        var defaultRecognizer = MultifingerGestureRecognizer()
        #expect(defaultRecognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(defaultRecognizer.process(points: moved, timestamp: 1.1).first != nil)

        var deliberateRecognizer = MultifingerGestureRecognizer(
            thresholds: GestureRecognitionThresholds(verticalActivationDistance: 0.02)
        )
        #expect(deliberateRecognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(deliberateRecognizer.process(points: moved, timestamp: 1.1).isEmpty)
    }

    @Test("Axis dominance rejects motion that is too diagonal")
    func axisDominance() {
        let start = fourTouches()
        let moved = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x + 0.01, y: $0.y + 0.006)
        }

        var defaultRecognizer = MultifingerGestureRecognizer()
        #expect(defaultRecognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(defaultRecognizer.process(points: moved, timestamp: 1.1).first != nil)

        var strictRecognizer = MultifingerGestureRecognizer(
            thresholds: GestureRecognitionThresholds(axisDominanceRatio: 2)
        )
        #expect(strictRecognizer.process(points: start, timestamp: 1).isEmpty)
        #expect(strictRecognizer.process(points: moved, timestamp: 1.1).isEmpty)
    }

    @Test("Update floors coalesce only their corresponding continuous axis")
    func continuousUpdateFloors() {
        let start = fourTouches()
        let horizontalBegin = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x + 0.03, y: $0.y)
        }
        let horizontalSmallUpdate = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x + 0.034, y: $0.y)
        }

        var defaultHorizontal = MultifingerGestureRecognizer()
        #expect(defaultHorizontal.process(points: start, timestamp: 1).isEmpty)
        #expect(defaultHorizontal.process(points: horizontalBegin, timestamp: 1.1).count == 1)
        #expect(defaultHorizontal.process(points: horizontalSmallUpdate, timestamp: 1.2).count == 1)

        var coalescedHorizontal = MultifingerGestureRecognizer(
            thresholds: GestureRecognitionThresholds(horizontalUpdateDistance: 0.008)
        )
        #expect(coalescedHorizontal.process(points: start, timestamp: 1).isEmpty)
        #expect(coalescedHorizontal.process(points: horizontalBegin, timestamp: 1.1).count == 1)
        #expect(coalescedHorizontal.process(points: horizontalSmallUpdate, timestamp: 1.2).isEmpty)

        let verticalBegin = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.03)
        }
        let verticalSmallUpdate = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x, y: $0.y + 0.032)
        }

        var defaultVertical = MultifingerGestureRecognizer()
        #expect(defaultVertical.process(points: start, timestamp: 1).isEmpty)
        #expect(defaultVertical.process(points: verticalBegin, timestamp: 1.1).count == 1)
        #expect(defaultVertical.process(points: verticalSmallUpdate, timestamp: 1.2).count == 1)

        var coalescedVertical = MultifingerGestureRecognizer(
            thresholds: GestureRecognitionThresholds(verticalDeltaNoiseFloor: 0.004)
        )
        #expect(coalescedVertical.process(points: start, timestamp: 1).isEmpty)
        #expect(coalescedVertical.process(points: verticalBegin, timestamp: 1.1).count == 1)
        #expect(coalescedVertical.process(points: verticalSmallUpdate, timestamp: 1.2).isEmpty)
    }

    @Test("Tap duration and movement thresholds are independent")
    func tapThresholds() {
        let start = fourTouches()

        var defaultDuration = MultifingerGestureRecognizer()
        #expect(defaultDuration.process(points: start, timestamp: 1).isEmpty)
        #expect(defaultDuration.process(points: [], timestamp: 1.4) == [.discrete(.fourFingerTap)])

        var shortDuration = MultifingerGestureRecognizer(
            thresholds: GestureRecognitionThresholds(tapMaximumDuration: 0.3)
        )
        #expect(shortDuration.process(points: start, timestamp: 1).isEmpty)
        #expect(shortDuration.process(points: [], timestamp: 1.4).isEmpty)

        let moved = start.map {
            TouchSample(identifier: $0.identifier, x: $0.x + 0.02, y: $0.y + 0.02)
        }
        var defaultMovement = MultifingerGestureRecognizer()
        #expect(defaultMovement.process(points: start, timestamp: 2).isEmpty)
        #expect(defaultMovement.process(points: moved, timestamp: 2.1).isEmpty)
        #expect(defaultMovement.process(points: [], timestamp: 2.2) == [.discrete(.fourFingerTap)])

        var strictMovement = MultifingerGestureRecognizer(
            thresholds: GestureRecognitionThresholds(tapMaximumMovement: 0.015)
        )
        #expect(strictMovement.process(points: start, timestamp: 2).isEmpty)
        #expect(strictMovement.process(points: moved, timestamp: 2.1).isEmpty)
        #expect(strictMovement.process(points: [], timestamp: 2.2).isEmpty)
    }

    @Test("Recognizer applies its captured thresholds to every contact lifecycle")
    func thresholdsAreCapturedForEveryLifecycle() {
        let start = fourTouches()
        let small = start.map { TouchSample(identifier: $0.identifier, x: $0.x + 0.012, y: $0.y) }
        let large = start.map { TouchSample(identifier: $0.identifier, x: $0.x + 0.03, y: $0.y) }

        // Control: production thresholds begin the switcher at the small movement.
        var control = MultifingerGestureRecognizer()
        #expect(control.process(points: start, timestamp: 1).isEmpty)
        #expect(control.process(points: small, timestamp: 1.1).count == 1)

        // A release and reset between lifecycles must not fall back to the defaults.
        var captured = MultifingerGestureRecognizer(
            thresholds: GestureRecognitionThresholds(horizontalActivationDistance: 0.02)
        )
        for lifecycle in 0..<2 {
            let offset = Double(lifecycle) * 10
            #expect(captured.process(points: start, timestamp: offset + 1).isEmpty)
            #expect(captured.process(points: small, timestamp: offset + 1.1).isEmpty)
            guard case .horizontalBegan = captured.process(points: large, timestamp: offset + 1.2).first else {
                Issue.record("Expected the captured activation distance to begin lifecycle \(lifecycle)")
                return
            }
            guard case .horizontalEnded = captured.process(points: [], timestamp: offset + 1.3).first else {
                Issue.record("Expected lifecycle \(lifecycle) to end on release")
                return
            }
            captured.reset()
        }
    }

    private func fourTouches() -> [TouchSample] {
        (0..<4).map {
            TouchSample(identifier: Int32($0), x: 0.2 + Double($0) * 0.1, y: 0.3)
        }
    }
}
