import Foundation

/// When each contact of one recorded example was lifted.
///
/// A deliberate sequential lift releases one contact per frame with a clear
/// pause between lifts. A natural tap or hold also releases its contacts on
/// slightly different frames, so only the pause distinguishes the two; a
/// simultaneous release reports several lifts on the same frame.
public struct GestureContactLiftTiming: Equatable, Sendable {
    /// The shortest pause between consecutive lifts that counts as deliberate.
    /// Teaching asks for twice the runtime's
    /// `ContactSequenceGestureRecognizer.minimumReleaseInterval`, so a gesture
    /// taught at this pace still matches when performed somewhat faster.
    public static let minimumSequentialLiftGap: TimeInterval =
        ContactSequenceGestureRecognizer.minimumReleaseInterval * 2

    public let releaseOrder: [Int]
    /// The elapsed time of the frame that first reported each lift, in
    /// release order. Lifts reported by the same frame share a time.
    public let liftTimes: [TimeInterval]

    public init(example: GestureRecordingExample) {
        var times: [TimeInterval] = []
        var reportedLiftCount = 0
        for sample in example.samples where sample.releaseOrder.count > reportedLiftCount {
            let newLiftCount = sample.releaseOrder.count - reportedLiftCount
            times.append(contentsOf: repeatElement(sample.elapsed, count: newLiftCount))
            reportedLiftCount = sample.releaseOrder.count
        }
        releaseOrder = example.terminalSample?.releaseOrder ?? []
        liftTimes = times
    }

    /// The shortest pause between two consecutive lifts, or nil when fewer
    /// than two lifts were observed.
    public var shortestGap: TimeInterval? {
        zip(liftTimes, liftTimes.dropFirst()).map { $1 - $0 }.min()
    }

    /// Whether every one of `fingerCount` contacts lifted on its own frame,
    /// separated from the previous lift by at least the minimum gap.
    public func isSequential(fingerCount: Int) -> Bool {
        guard fingerCount >= 2,
            releaseOrder.count == fingerCount,
            liftTimes.count == fingerCount,
            let shortestGap
        else { return false }
        return shortestGap + 0.000_001 >= Self.minimumSequentialLiftGap
    }
}
