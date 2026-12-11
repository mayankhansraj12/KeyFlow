import CoreGraphics
import Foundation
import KeyFlowCore

/// Who receives the up phase of a consumed physical click.
enum SuppressedClickOwner: Equatable, Sendable {
    case gesture(fingerCount: Int)
    case calibration(GestureCalibrationClickEvent)
}

enum TapMouseButton: Sendable {
    case left
    case right
}

/// Pairs each consumed mouse-down with exactly one mouse-up of the same button.
/// A pairing matches only the up carrying the down's HID mouse event number,
/// expires, and is replaced by the next press of that button, so an up the tap
/// never saw cannot cause a later, unrelated mouse-up to be swallowed.
struct MouseUpSuppressionTable: Sendable {
    /// A consumed click held longer than this releases its up to the system.
    static let maximumPairingAge: TimeInterval = 10

    private struct Pairing: Sendable {
        let eventNumber: Int64
        let timestamp: TimeInterval
        let owner: SuppressedClickOwner
    }

    private var left: Pairing?
    private var right: Pairing?

    mutating func suppress(
        button: TapMouseButton,
        eventNumber: Int64,
        timestamp: TimeInterval,
        owner: SuppressedClickOwner
    ) {
        let pairing = Pairing(eventNumber: eventNumber, timestamp: timestamp, owner: owner)
        switch button {
        case .left: left = pairing
        case .right: right = pairing
        }
    }

    /// A new press of `button` proves any unanswered pairing for it is stale.
    mutating func discard(button: TapMouseButton) {
        switch button {
        case .left: left = nil
        case .right: right = nil
        }
    }

    /// Returns the owner when this mouse-up belongs to a consumed mouse-down.
    mutating func takeOwner(
        button: TapMouseButton,
        eventNumber: Int64,
        timestamp: TimeInterval
    ) -> SuppressedClickOwner? {
        let pairing: Pairing?
        switch button {
        case .left: pairing = left
        case .right: pairing = right
        }
        guard let pairing, pairing.eventNumber == eventNumber else { return nil }
        discard(button: button)
        guard timestamp - pairing.timestamp <= Self.maximumPairingAge else { return nil }
        return pairing.owner
    }

    mutating func removeCalibrationPairings() {
        if case .calibration = left?.owner { left = nil }
        if case .calibration = right?.owner { right = nil }
    }

    mutating func removeAll() {
        left = nil
        right = nil
    }
}

/// Keeps the system-gesture suppression decision stable for one native
/// gesture stream instead of re-deciding on every event, so a settings change
/// or a contact count that is latched late cannot start or stop suppression
/// in the middle of a Dock or Mission Control transition.
///
/// A stream starts at the first gesture event after a begin-gesture event, an
/// end-gesture event, or a quiet gap. Its decision is made when the contact
/// count first becomes known; if that takes longer than `settlingWindow`, the
/// system may already be mid-transition and the stream stays native. A change
/// to a different known count is a new gesture and is decided again. Events
/// without known contacts always pass, as before. Which native gesture
/// families send begin/end events is not documented, so the gap is the
/// boundary that always applies.
struct SystemGestureSuppressionLatch: Sendable {
    static let lifecycleGap: TimeInterval = 0.25
    static let settlingWindow: TimeInterval = 0.1
    static let beginGestureEventType: UInt32 = 19
    static let endGestureEventType: UInt32 = 20

    private var startedAt: TimeInterval = 0
    private var lastEventTimestamp: TimeInterval?
    private var fingerCount = 0
    private var suppresses = false

    mutating func shouldSuppress(
        eventType: UInt32,
        fingerCount count: Int,
        timestamp: TimeInterval,
        decide: (Int) -> Bool
    ) -> Bool {
        let continues =
            eventType != Self.beginGestureEventType
            && lastEventTimestamp.map { timestamp - $0 <= Self.lifecycleGap } == true
        if !continues {
            startedAt = timestamp
            fingerCount = 0
            suppresses = false
        }
        lastEventTimestamp = eventType == Self.endGestureEventType ? nil : timestamp
        guard count > 0 else { return false }
        if fingerCount == 0 {
            suppresses = timestamp - startedAt <= Self.settlingWindow && decide(count)
            fingerCount = count
        } else if count != fingerCount {
            suppresses = decide(count)
            fingerCount = count
        }
        return suppresses
    }

    mutating func reset() {
        lastEventTimestamp = nil
        fingerCount = 0
        suppresses = false
    }
}

extension ModifierKeys {
    init(cgEventFlags flags: CGEventFlags) {
        var value: ModifierKeys = []
        if flags.contains(.maskCommand) { value.insert(.command) }
        if flags.contains(.maskAlternate) { value.insert(.option) }
        if flags.contains(.maskControl) { value.insert(.control) }
        if flags.contains(.maskShift) { value.insert(.shift) }
        if flags.contains(.maskSecondaryFn) { value.insert(.function) }
        self = value
    }
}

extension TriggerKind {
    /// The built-in click trigger for a physical click with `fingerCount` contacts.
    static func physicalClick(fingerCount: Int) -> TriggerKind? {
        switch fingerCount {
        case 3: .threeFingerClick
        case 4: .fourFingerClick
        case 5: .fiveFingerClick
        default: nil
        }
    }
}
