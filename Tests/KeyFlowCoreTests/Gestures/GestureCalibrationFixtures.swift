import Foundation

@testable import KeyFlowCore

enum GestureCalibrationFixtures {
    static func completeMeasurements() -> [GestureCalibrationMeasurement] {
        [
            measurement(kind: .neutralContacts, frames: neutralFrames(includeRelease: false)),
            measurement(kind: .tap, frames: tapFrames()),
            measurement(
                kind: .physicalClick,
                frames: tapFrames(),
                physicalMouseDownCount: 1,
                physicalMouseUpCount: 1,
                synthesizeEvents: false
            ),
            measurement(kind: .verticalSweep, direction: .up, frames: verticalFrames()),
            measurement(
                kind: .horizontalSweep,
                direction: .right,
                frames: horizontalFrames()
            ),
            measurement(
                kind: .diagonalRejection,
                direction: .diagonalUpRight,
                frames: diagonalFrames()
            ),
            measurement(
                kind: .stillnessRejection,
                frames: neutralFrames(includeRelease: true)
            ),
        ]
    }

    static func measurement(
        kind: GestureCalibrationTrialKind,
        fingerCount: Int = 4,
        direction: GestureCalibrationDirection? = nil,
        attempt: Int = 1,
        frames: [CalibrationFrameMetric],
        physicalMouseDownCount: Int = 0,
        physicalMouseUpCount: Int = 0,
        synthesizeEvents: Bool = true
    ) -> GestureCalibrationMeasurement {
        guard
            let trial = try? GestureCalibrationTrial(
                kind: kind,
                expectedFingerCount: fingerCount,
                direction: direction,
                attempt: attempt
            )
        else {
            preconditionFailure("Fixture trial must be valid")
        }
        let events = synthesizeEvents ? recognitionEvents(for: frames) : []
        guard
            let measurement = try? GestureCalibrationMeasurement(
                trial: trial,
                frames: frames,
                observedEvents: events,
                physicalMouseDownCount: physicalMouseDownCount,
                physicalMouseUpCount: physicalMouseUpCount
            )
        else {
            preconditionFailure("Fixture measurement must remain bounded")
        }
        return measurement
    }

    static func neutralFrames(includeRelease: Bool) -> [CalibrationFrameMetric] {
        var points: [(TimeInterval, Int, Double, Double)] = []
        for index in 0..<24 {
            let jitter = index.isMultiple(of: 2) ? 0.000_08 : -0.000_08
            points.append((Double(index) * 0.025, 4, 0.5 + jitter, 0.5 - jitter))
        }
        if includeRelease {
            points.append((0.625, 0, 0.5, 0.5))
        }
        return frames(from: points)
    }

    static func tapFrames() -> [CalibrationFrameMetric] {
        frames(
            from: [
                (0.00, 4, 0.50, 0.50),
                (0.08, 4, 0.501, 0.500),
                (0.18, 0, 0.501, 0.500),
            ]
        )
    }

    static func verticalFrames() -> [CalibrationFrameMetric] {
        frames(
            from: [
                (0.00, 4, 0.50, 0.50),
                (0.04, 4, 0.50, 0.504),
                (0.08, 4, 0.50, 0.512),
                (0.12, 4, 0.50, 0.520),
                (0.16, 4, 0.50, 0.530),
                (0.20, 0, 0.50, 0.530),
            ]
        )
    }

    static func horizontalFrames() -> [CalibrationFrameMetric] {
        frames(
            from: [
                (0.00, 4, 0.50, 0.50),
                (0.04, 4, 0.504, 0.50),
                (0.08, 4, 0.512, 0.50),
                (0.12, 4, 0.520, 0.50),
                (0.16, 4, 0.530, 0.50),
                (0.20, 0, 0.530, 0.50),
            ]
        )
    }

    static func diagonalFrames(x: Double = 0.030, y: Double = 0.030) -> [CalibrationFrameMetric] {
        frames(
            from: [
                (0.00, 4, 0.50, 0.50),
                (0.05, 4, 0.50 + x * 0.4, 0.50 + y * 0.4),
                (0.10, 4, 0.50 + x * 0.7, 0.50 + y * 0.7),
                (0.15, 4, 0.50 + x, 0.50 + y),
                (0.20, 0, 0.50 + x, 0.50 + y),
            ]
        )
    }

    static func frames(
        from points: [(TimeInterval, Int, Double, Double)]
    ) -> [CalibrationFrameMetric] {
        guard let initial = points.first else { return [] }
        var previous = initial
        return points.map { point in
            defer { previous = point }
            return CalibrationFrameMetric(
                elapsed: point.0,
                contactCount: point.1,
                centroidX: point.2,
                centroidY: point.3,
                centroidDeltaX: point.2 - previous.2,
                centroidDeltaY: point.3 - previous.3,
                maximumContactDisplacement: hypot(
                    point.2 - initial.2,
                    point.3 - initial.3
                ),
                contactSpread: 0.08
            )
        }
    }

    private static func recognitionEvents(
        for frames: [CalibrationFrameMetric]
    ) -> [GestureCalibrationObservedEvent] {
        var recognizer = MultifingerGestureRecognizer()
        return frames.flatMap { frame in
            recognizer.process(
                points: touchSamples(for: frame),
                timestamp: frame.elapsed
            ).map { GestureCalibrationObservedEvent(elapsed: frame.elapsed, event: $0) }
        }
    }

    private static func touchSamples(for frame: CalibrationFrameMetric) -> [TouchSample] {
        guard frame.contactCount > 0 else { return [] }
        return (0..<frame.contactCount).map { index in
            TouchSample(
                identifier: Int32(index + 1),
                x: frame.centroidX + (Double(index) - 1.5) * 0.02,
                y: frame.centroidY
            )
        }
    }
}
