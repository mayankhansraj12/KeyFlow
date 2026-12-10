import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Gesture calibration capture performance", .serialized)
@MainActor
struct GestureCalibrationPerformanceTests {
    @Test("A maximum trial remains bounded in time and metric storage")
    func performanceBudgetCalibrationCapture() throws {
        let trial = try GestureCalibrationTrial(
            kind: .neutralContacts,
            expectedFingerCount: 5
        )
        let samples = (0..<5).map { index in
            TouchSample(
                identifier: Int32(index + 1),
                x: 0.4 + Double(index) * 0.03,
                y: 0.5
            )
        }
        var capture: GestureCalibrationCapture?
        var measurement: GestureCalibrationMeasurement?

        // The budget is 500 ms per maximum trial. The fastest of three trials
        // must fit it, so a burst of machine load cannot fail a healthy build.
        let clock = ContinuousClock()
        var fastest = Duration.seconds(60)
        for _ in 0..<3 {
            let trialCapture = GestureCalibrationCapture(sessionID: UUID(), trial: trial)
            let elapsed = try clock.measure {
                for index in 0..<GestureCalibrationMeasurement.maximumFrameCount {
                    _ = trialCapture.receive(samples: samples, timestamp: Double(index) / 120)
                }
                _ = trialCapture.receive(samples: samples, timestamp: 5)
                measurement = try trialCapture.measurement()
            }
            capture = trialCapture
            fastest = min(fastest, elapsed)
        }

        let frames = try #require(measurement).frames
        let metricPayloadBytes = frames.count * MemoryLayout<CalibrationFrameMetric>.stride
        #expect(capture?.didReachCapacity == true)
        #expect(frames.count == GestureCalibrationMeasurement.maximumFrameCount - 1)
        #expect(metricPayloadBytes < 2 * 1_024 * 1_024)
        #expect(fastest < wallClockBudget(.milliseconds(500)))
    }
}
