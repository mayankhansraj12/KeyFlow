import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Gesture calibration performance", .serialized)
struct GestureCalibrationPerformanceTests {
    @Test("Deterministic analysis stays off-callback and within its regression budget")
    func performanceBudgetCalibrationAnalysis() {
        let measurements = GestureCalibrationFixtures.completeMeasurements()
        let start = ContinuousClock.now
        var readyCount = 0

        for _ in 0..<100 {
            if case .ready = GestureCalibrationAnalyzer.analyze(measurements: measurements) {
                readyCount += 1
            }
        }

        let elapsed = ContinuousClock.now - start
        #expect(readyCount == 100)
        #expect(elapsed < wallClockBudget(.seconds(2)))
    }
}
