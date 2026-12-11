import CoreGraphics
import Foundation

/// A click-down the event tap consumed on a custom gesture's behalf.
struct RedeliverableClick: Equatable, Sendable {
    let button: TapMouseButton
    let eventNumber: Int64
    let location: CGPoint
    let clickState: Int64
    let flags: UInt64
    let downTime: TimeInterval
}

/// Hands a consumed gesture click back to the system when the custom candidate it
/// was consumed for failed without any action. It is replayed only while the
/// replay is indistinguishable from a slightly late native click: as a
/// marker-stamped down/up pair at the original location and click count, within
/// `maximumAge` of the press, with the pointer still within
/// `maximumPointerTravel` of where it was pressed, and with no other keyboard or
/// mouse input in between. A drag, a long press, or a click followed by other
/// input is never replayed, because a late replay would reorder or redirect it.
/// The real mouse-up of a consumed click always stays consumed: the replay posts
/// its own up, so an application never sees an up without its down.
struct ConsumedClickRedelivery: Sendable {
    static let maximumAge: TimeInterval = 0.5
    static let maximumPointerTravel: CGFloat = 4

    private var click: RedeliverableClick?
    private var upLocation: CGPoint?
    private var isRejected = false

    /// A gesture consumed this click-down; it replaces any earlier record.
    mutating func consumed(_ click: RedeliverableClick) {
        self = ConsumedClickRedelivery()
        self.click = click
    }

    /// Other input reached the tap, or the tap lost events: an earlier consumed
    /// click must never be replayed after it.
    mutating func invalidate() {
        self = ConsumedClickRedelivery()
    }

    /// The consumed click's own mouse-up arrived (and is consumed). Returns the
    /// click to replay now when its candidate already failed.
    mutating func mouseUp(
        button: TapMouseButton,
        eventNumber: Int64,
        location: CGPoint,
        time: TimeInterval
    ) -> RedeliverableClick? {
        guard let click, click.button == button, click.eventNumber == eventNumber else { return nil }
        guard isRejected else {
            upLocation = location
            return nil
        }
        invalidate()
        return Self.isReplayable(click, at: time, pointer: location) ? click : nil
    }

    /// The candidate the most recent consumed click went to failed without any
    /// action. Returns the click to replay now when its mouse-up was already
    /// consumed; otherwise it is replayed when that mouse-up arrives.
    mutating func reject(time: TimeInterval, pointer: CGPoint?) -> RedeliverableClick? {
        guard let click else { return nil }
        guard let upLocation else {
            isRejected = true
            return nil
        }
        invalidate()
        guard let pointer, Self.distance(upLocation, click.location) <= Self.maximumPointerTravel else {
            return nil
        }
        return Self.isReplayable(click, at: time, pointer: pointer) ? click : nil
    }

    private static func isReplayable(_ click: RedeliverableClick, at time: TimeInterval, pointer: CGPoint) -> Bool {
        time - click.downTime <= maximumAge && distance(pointer, click.location) <= maximumPointerTravel
    }

    private static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        hypot(lhs.x - rhs.x, lhs.y - rhs.y)
    }
}

enum SyntheticClickReplay {
    /// Posts `click` as a down/up pair stamped with `marker`, so KeyFlow's own tap
    /// passes both through.
    static func post(_ click: RedeliverableClick, marker: Int64) {
        let button: CGMouseButton = click.button == .left ? .left : .right
        let types: [CGEventType] =
            click.button == .left ? [.leftMouseDown, .leftMouseUp] : [.rightMouseDown, .rightMouseUp]
        let events = types.compactMap {
            CGEvent(mouseEventSource: nil, mouseType: $0, mouseCursorPosition: click.location, mouseButton: button)
        }
        guard events.count == types.count else { return }
        for event in events {
            event.flags = CGEventFlags(rawValue: click.flags)
            event.setIntegerValueField(.mouseEventClickState, value: click.clickState)
            event.setIntegerValueField(.eventSourceUserData, value: marker)
        }
        for event in events { event.post(tap: .cghidEventTap) }
    }
}
