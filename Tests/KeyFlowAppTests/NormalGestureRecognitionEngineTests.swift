import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Normal gesture recognition transport", .serialized)
struct NormalGestureRecognitionEngineTests {
    @Test("Mailbox preserves origin, latest movement, and final release")
    func mailboxCoalescingPreservesLifecycle() {
        var mailbox = NormalGestureFrameMailbox(capacity: 8)

        #expect(mailbox.offer(frame(count: 4, x: 0.40, timestamp: 0)) == .enqueued)
        #expect(mailbox.offer(frame(count: 4, x: 0.42, timestamp: 1)) == .enqueued)
        #expect(mailbox.offer(frame(count: 4, x: 0.48, timestamp: 2)) == .coalesced)
        #expect(mailbox.offer(frame(count: 0, x: 0, timestamp: 3)) == .enqueued)

        var frames: [RawTouchFrame] = []
        var overflowed = false
        while true {
            let value = mailbox.takeNext()
            overflowed = overflowed || value.overflowed
            guard let frame = value.frame else { break }
            frames.append(frame)
        }
        #expect(!overflowed)
        #expect(frames.map(\.timestamp) == [0, 2, 3])
        #expect(frames.map { $0.points.count } == [4, 4, 0])
    }

    @Test("Mailbox overflow is bounded and preserves the newest release path")
    func mailboxOverflowIsBounded() {
        var mailbox = NormalGestureFrameMailbox(capacity: 3)

        _ = mailbox.offer(frame(count: 1, x: 0.4, timestamp: 0))
        _ = mailbox.offer(frame(count: 2, x: 0.4, timestamp: 1))
        _ = mailbox.offer(frame(count: 3, x: 0.4, timestamp: 2))
        #expect(mailbox.offer(frame(count: 4, x: 0.4, timestamp: 3)) == .overflowed)
        #expect(mailbox.frames.count == 1)
        #expect(mailbox.offer(frame(count: 0, x: 0, timestamp: 4)) == .enqueued)

        let first = mailbox.takeNext()
        let second = mailbox.takeNext()
        #expect(first.overflowed)
        #expect(first.frame?.points.count == 4)
        #expect(second.frame?.points.count == 0)
        #expect(mailbox.frames.isEmpty)
    }

    @Test("Engine skips unrelated counts but preserves configured fixed lifecycles")
    func exactFixedDemand() {
        let engine = NormalGestureRecognitionEngine { _ in }
        let configured = engine.updateSnapshot(
            .empty,
            fixedGestureContactCounts: [4],
            lockUntilRelease: false,
            contactCount: 0
        )

        let unrelated = engine.processSynchronously(frame(count: 3, x: 0.4, timestamp: 0))
        let began = engine.processSynchronously(frame(count: 4, x: 0.4, timestamp: 1))
        let moved = engine.processSynchronously(frame(count: 4, x: 0.32, timestamp: 1.1))
        let ended = engine.processSynchronously(frame(count: 0, x: 0, timestamp: 1.2))
        let metrics = engine.metricsSnapshot()

        #expect(unrelated.generation == configured.generation)
        #expect(unrelated.fixedEvents.isEmpty)
        #expect(began.fixedEvents.isEmpty)
        #expect(
            moved.fixedEvents.contains(where: { event in
                if case .horizontalBegan = event { return true }
                return false
            }))
        #expect(
            ended.fixedEvents.contains(where: { event in
                if case .horizontalEnded = event { return true }
                return false
            }))
        #expect(metrics.processedFrames == 4)
        #expect(metrics.irrelevantFrames == 1)
    }

    @Test("Normal delivery does not enqueue one main-actor result per unchanged raw frame")
    func unchangedFramesDoNotPublishRepeatedResults() {
        let recorder = RecognitionResultRecorder()
        let released = DispatchSemaphore(value: 0)
        let engine = NormalGestureRecognitionEngine { result in
            recorder.append(result)
            if result.contactCount == 0 { released.signal() }
        }
        _ = engine.updateSnapshot(
            .empty,
            fixedGestureContactCounts: [4],
            lockUntilRelease: false,
            contactCount: 0
        )

        engine.enqueue(frame(count: 4, x: 0.4, timestamp: 0))
        for index in 1...120 {
            engine.enqueue(
                frame(count: 4, x: 0.4, timestamp: Double(index) / 120)
            )
        }
        engine.enqueue(frame(count: 0, x: 0, timestamp: 1.1))

        #expect(released.wait(timeout: .now() + 1) == .success)
        let metrics = engine.metricsSnapshot()
        #expect(recorder.results.count == 2)
        #expect(metrics.receivedFrames == 122)
        #expect(metrics.publishedResults == 2)
        #expect(metrics.mailboxHighWaterMark <= 8)
    }

    @Test("Fixed normal recognition stays within its deterministic hot-path budget")
    func performanceBudgetFixedRecognition() {
        let engine = NormalGestureRecognitionEngine { _ in }
        _ = engine.updateSnapshot(
            .empty,
            fixedGestureContactCounts: [4],
            lockUntilRelease: false,
            contactCount: 0
        )
        let points = frame(count: 4, x: 0.4, timestamp: 0).points
        let start = ContinuousClock.now

        for index in 0..<10_000 {
            _ = engine.processSynchronously(
                RawTouchFrame(points: points, timestamp: Double(index) / 120)
            )
        }
        _ = engine.processSynchronously(frame(count: 0, x: 0, timestamp: 100))

        #expect(engine.metricsSnapshot().processedFrames == 10_001)
        #expect(ContinuousClock.now - start < wallClockBudget(.seconds(2)))
    }

    private func frame(
        count: Int,
        x: CGFloat,
        timestamp: TimeInterval
    ) -> RawTouchFrame {
        RawTouchFrame(
            points: (0..<count).map { index in
                RawTouchPoint(
                    identifier: Int32(index + 1),
                    state: 4,
                    x: x + CGFloat(index) * 0.03,
                    y: 0.5,
                    size: 1
                )
            },
            timestamp: timestamp
        )
    }
}

private final class RecognitionResultRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [NormalGestureRecognitionResult] = []

    var results: [NormalGestureRecognitionResult] {
        lock.withLock { storage }
    }

    func append(_ result: NormalGestureRecognitionResult) {
        lock.withLock { storage.append(result) }
    }
}
