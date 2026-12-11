import Foundation
import KeyFlowCore

/// Decides which normal-route results cross to the main actor. Contact-count
/// changes, fixed events and terminal custom updates always cross; continuous
/// custom changes at most at display rate. A custom `.possible`, `.ambiguous` or
/// `.noMatch` update crosses only when something the main actor acts on changed:
/// the update kind, its finger count or starting zone, or which candidates
/// survive with which statuses (that decides early-reservation ownership).
/// Progress values alone never cause a main-actor hop.
struct NormalGestureResultPublication {
    static let maximumChangesPerSecond = 60.0

    private var lastContactCount: Int
    private var lastUpdate: CustomGestureRuntimeUpdate?
    private var lastChangeTime: TimeInterval = -.infinity

    init(contactCount: Int = -1) {
        lastContactCount = contactCount
    }

    mutating func shouldPublish(_ result: NormalGestureRecognitionResult) -> Bool {
        var publishes = result.contactCount != lastContactCount || !result.fixedEvents.isEmpty
        if let update = result.customUpdate {
            switch update.arbitration {
            case .changed:
                let timestamp = update.motion?.timestamp ?? 0
                if timestamp - lastChangeTime + 0.000_000_001 >= 1 / Self.maximumChangesPerSecond {
                    publishes = true
                }
            case .possible, .ambiguous, .noMatch:
                if !update.matchesForPublication(lastUpdate) { publishes = true }
            case .committed, .ended, .cancelled:
                publishes = true
            }
            if publishes {
                lastUpdate = update
                if case .changed = update.arbitration { lastChangeTime = update.motion?.timestamp ?? 0 }
            }
        }
        if publishes { lastContactCount = result.contactCount }
        return publishes
    }
}

extension CustomGestureRuntimeUpdate {
    /// True when `other` is the same kind of non-winning update for the same
    /// fingers and zone, with the same candidates holding the same statuses.
    fileprivate func matchesForPublication(_ other: CustomGestureRuntimeUpdate?) -> Bool {
        guard let other, other.fingerCount == fingerCount, other.initialZone == initialZone,
            other.snapshotGeneration == snapshotGeneration
        else { return false }
        switch (arbitration, other.arbitration) {
        case let (.possible(lhs), .possible(rhs)), let (.ambiguous(lhs), .ambiguous(rhs)):
            return lhs.count == rhs.count
                && zip(lhs, rhs).allSatisfy { $0.id == $1.id && $0.status == $1.status }
        case (.noMatch, .noMatch):
            return true
        default:
            return false
        }
    }
}
