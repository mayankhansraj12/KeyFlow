import Foundation
import KeyFlowCore

/// One physical contact lifecycle on the normal route: which recognizer owns
/// it, and which contacts it has seen. Whoever wins first owns the whole
/// lifecycle, so one physical gesture never fires a built-in and a custom
/// action together.
struct NormalGestureLifecycle: Sendable {
    enum Owner: Sendable {
        case none
        case custom
        case fixed
    }

    private(set) var owner = Owner.none
    private(set) var isFixedActive = false
    private var contactIdentifiers: Set<Int32> = []

    /// True when a frame shares no contact with a lifecycle still believed
    /// active: that lifecycle's release frame was missed (sleep, device drop).
    func isStale(given points: [RawTouchPoint]) -> Bool {
        guard isFixedActive || owner != .none, !points.isEmpty else { return false }
        return !points.contains { contactIdentifiers.contains($0.identifier) }
    }

    mutating func observe(_ points: [RawTouchPoint]) {
        for point in points { contactIdentifiers.insert(point.identifier) }
    }

    mutating func beginFixed() {
        isFixedActive = true
    }

    /// Returns true when `candidate` became the owner.
    mutating func claim(_ candidate: Owner) -> Bool {
        guard owner == .none, candidate != .none else { return false }
        owner = candidate
        return true
    }

    mutating func end() {
        self = NormalGestureLifecycle()
    }
}

/// The built-in triggers that currently have a mapping, used to tell whether
/// a fixed recognition event will act and so owns its physical gesture.
struct FixedGestureConsumers: Sendable {
    let triggers: Set<TriggerKind>

    func acts(on event: GestureRecognitionEvent) -> Bool {
        switch event {
        case let .discrete(trigger):
            triggers.contains(trigger)
        case .horizontalBegan:
            triggers.contains(.fourFingerHorizontalSwipe)
        case let .verticalChanged(fingerCount, _):
            switch fingerCount {
            case 4: triggers.contains(.fourFingerSwipeUp) || triggers.contains(.fourFingerSwipeDown)
            case 5: triggers.contains(.fiveFingerSwipeUp) || triggers.contains(.fiveFingerSwipeDown)
            default: false
            }
        case .verticalEnded, .verticalCancelled, .horizontalChanged, .horizontalEnded,
            .horizontalCancelled:
            false
        }
    }
}
