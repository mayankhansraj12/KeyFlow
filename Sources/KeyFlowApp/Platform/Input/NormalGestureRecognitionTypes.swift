import Foundation
import KeyFlowCore

struct NormalGestureRecognitionResult: Sendable {
    let generation: UInt64
    let contactCount: Int
    let customUpdate: CustomGestureRuntimeUpdate?
    let fixedEvents: [GestureRecognitionEvent]
}

extension CustomGestureRuntimeUpdate {
    /// The cancellation that stands in for a terminal update from a stale
    /// recognition generation: it may end what is active, never dispatch.
    var terminalCancellation: CustomGestureRuntimeUpdate? {
        let gestureID: UUID?
        switch arbitration {
        case let .ended(summary): gestureID = summary.id
        case let .cancelled(cancelledID): gestureID = cancelledID
        case .possible, .committed, .changed, .ambiguous, .noMatch: return nil
        }
        return CustomGestureRuntimeUpdate(
            snapshotGeneration: snapshotGeneration,
            fingerCount: fingerCount,
            initialZone: initialZone,
            arbitration: .cancelled(gestureID),
            motion: motion
        )
    }
}

struct NormalGestureRecognitionMetrics: Equatable, Sendable {
    static let zero = Self(
        receivedFrames: 0,
        coalescedFrames: 0,
        processedFrames: 0,
        irrelevantFrames: 0,
        publishedResults: 0,
        overflowCount: 0,
        mailboxHighWaterMark: 0
    )

    let receivedFrames: UInt64
    let coalescedFrames: UInt64
    let processedFrames: UInt64
    let irrelevantFrames: UInt64
    let publishedResults: UInt64
    let overflowCount: UInt64
    let mailboxHighWaterMark: Int
}

struct NormalGestureFrameMailbox {
    enum OfferResult: Equatable, Sendable {
        case enqueued
        case coalesced
        case overflowed
    }

    private(set) var frames: [RawTouchFrame] = []
    private(set) var didOverflow = false
    let capacity: Int

    init(capacity: Int = 8) {
        // Origin, latest movement, and final release must always fit together.
        self.capacity = max(capacity, 3)
        frames.reserveCapacity(self.capacity)
    }

    mutating func offer(_ frame: RawTouchFrame) -> OfferResult {
        // Preserve the first frame of every same-count segment so recognition
        // retains the gesture's true origin. Once both an origin and a
        // replaceable movement frame are buffered, only the newest movement
        // needs to survive until the worker drains the mailbox.
        if frames.count >= 2,
            let lastIndex = frames.indices.last,
            !frame.points.isEmpty,
            frames[lastIndex].points.count == frame.points.count,
            frames[lastIndex - 1].points.count == frame.points.count
        {
            frames[lastIndex] = frame
            return .coalesced
        }
        if frames.count < capacity {
            frames.append(frame)
            return .enqueued
        }
        didOverflow = true
        frames.removeAll(keepingCapacity: true)
        frames.append(frame)
        return .overflowed
    }

    mutating func takeNext() -> (frame: RawTouchFrame?, overflowed: Bool) {
        let overflowed = didOverflow
        didOverflow = false
        guard !frames.isEmpty else { return (nil, overflowed) }
        return (frames.removeFirst(), overflowed)
    }

    /// Discards pending frames for a generation bump. The newest pending
    /// release, and any frames after it, survive: dropping a release would
    /// leave the engine and the contact latch waiting for a lifecycle end that
    /// already happened. Returns whether contacts were down at the newest
    /// pending frame, or nil when nothing was pending.
    mutating func discardRetainingRelease() -> Bool? {
        didOverflow = false
        guard let newest = frames.last else { return nil }
        if let releaseIndex = frames.lastIndex(where: { $0.points.isEmpty }) {
            frames.removeFirst(releaseIndex)
        } else {
            frames.removeAll(keepingCapacity: true)
        }
        return !newest.points.isEmpty
    }
}
