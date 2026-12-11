import Foundation
import KeyFlowCore

enum GestureCreatorAttemptVerdict: Equatable {
    case accepted
    case rejected

    var isSuccess: Bool {
        self == .accepted
    }
}

struct GestureCreatorAttemptResult: Identifiable, Equatable {
    let id: UUID
    let sequenceNumber: Int
    let expectation: GestureTestExpectation
    let verdict: GestureCreatorAttemptVerdict
    let title: String
    let detail: String
    let metrics: GestureExampleMetrics?

    init(
        id: UUID = UUID(),
        sequenceNumber: Int,
        expectation: GestureTestExpectation,
        verdict: GestureCreatorAttemptVerdict,
        title: String,
        detail: String,
        metrics: GestureExampleMetrics?
    ) {
        self.id = id
        self.sequenceNumber = sequenceNumber
        self.expectation = expectation
        self.verdict = verdict
        self.title = title
        self.detail = detail
        self.metrics = metrics
    }
}
