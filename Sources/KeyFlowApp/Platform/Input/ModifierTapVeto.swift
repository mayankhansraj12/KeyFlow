import CoreGraphics
import Foundation

/// The last check before a modifier tap runs its action, for input the event
/// tap cannot see. Asked only when a tap is about to fire.
struct ModifierTapVeto: Sendable {
    /// macOS hides key presses while Secure Input is on, so typing a capital
    /// letter in a password field looks exactly like a tap of ⇧.
    var isSecureInputOn: @Sendable () -> Bool
    /// Seconds since the hardware last produced an event of this type.
    var secondsSinceLast: @Sendable (CGEventType) -> TimeInterval

    /// Scrolling, dragging, and extra mouse buttons aren't in the tap's mask;
    /// keys and clicks are checked too in case the tap missed one.
    static let activityTypes: [CGEventType] = [
        .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
    ]

    /// Whether a tap whose first press was `elapsed` seconds ago must not fire.
    func blocksTap(startedAgo elapsed: TimeInterval) -> Bool {
        isSecureInputOn() || Self.activityTypes.contains { secondsSinceLast($0) <= elapsed }
    }

    static let system: ModifierTapVeto = {
        let probe = CarbonSecureInputProbe()
        return ModifierTapVeto(
            isSecureInputOn: { probe.isSecureInputEnabled() },
            secondsSinceLast: { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }
        )
    }()
}
