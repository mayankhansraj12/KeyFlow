import Foundation
import KeyFlowCore

/// Latches the highest supported contact count of a touch lifecycle so a
/// staggered release keeps being classified as the gesture that was made.
/// Once the live count has stayed lower for `releaseGracePeriod`, the latch
/// decays to it: a later click or pinch with the remaining contacts is
/// classified by what is actually on the surface. Decay is evaluated lazily
/// from timestamps, because the provider sends no frames while contacts rest.
struct GestureContactLatch: Equatable, Sendable {
    static let releaseGracePeriod: TimeInterval = 0.15

    private(set) var activeFingerCount = 0
    private(set) var liveContactCount = 0
    private var loweredAt: TimeInterval?
    private var isSuspendedUntilRelease = false

    init() {}

    /// A latch already holding `contactCount`, as if those contacts had landed.
    init(contactCount: Int) {
        _ = update(contactCount: contactCount)
    }

    /// Returns the new latched count when it changes.
    mutating func update(
        contactCount: Int,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Int? {
        let previous = activeFingerCount
        guard contactCount > 0 else {
            self = GestureContactLatch()
            return previous == 0 ? nil : 0
        }
        liveContactCount = contactCount
        guard !isSuspendedUntilRelease else { return nil }
        decay(at: timestamp)
        if GestureFrame.supportedContactCounts.contains(contactCount),
            contactCount > activeFingerCount
        {
            activeFingerCount = contactCount
            loweredAt = nil
        } else if contactCount < activeFingerCount {
            loweredAt = loweredAt ?? timestamp
        } else {
            loweredAt = nil
        }
        return activeFingerCount == previous ? nil : activeFingerCount
    }

    /// The count clicks and system gestures are classified by at `timestamp`.
    func effectiveFingerCount(at timestamp: TimeInterval) -> Int {
        var latch = self
        latch.decay(at: timestamp)
        return latch.activeFingerCount
    }

    /// Abandons the current lifecycle: report no contacts until every contact
    /// has released, so native input is never suppressed on behalf of a
    /// lifecycle KeyFlow will no longer recognize.
    mutating func suspendUntilRelease() {
        guard liveContactCount > 0 else { return }
        activeFingerCount = 0
        loweredAt = nil
        isSuspendedUntilRelease = true
    }

    private mutating func decay(at timestamp: TimeInterval) {
        guard let loweredAt, timestamp - loweredAt >= Self.releaseGracePeriod else { return }
        activeFingerCount = liveContactCount
        self.loweredAt = nil
    }
}
