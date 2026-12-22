/// One modifier key going down or up, reduced to what tap detection needs.
public struct ModifierInputEvent: Equatable, Sendable {
    public var keyCode: UInt16
    public var isDown: Bool
    /// Whether any other modifier, fn included, was held at that moment.
    public var otherModifierHeld: Bool
    /// Seconds on the same monotonic clock as `KeyInputEvent.timestamp`.
    public var timestamp: Double

    public init(keyCode: UInt16, isDown: Bool, otherModifierHeld: Bool = false, timestamp: Double) {
        self.keyCode = keyCode
        self.isDown = isDown
        self.otherModifierHeld = otherModifierHeld
        self.timestamp = timestamp
    }
}

/// A modifier-tap rule that is ready to run.
public struct ModifierTapMatch: Equatable, Sendable {
    /// The position in `RuntimeSnapshot.keyboardMappings` of the rule to run.
    public let ruleIndex: Int32
    /// When the first press of the gesture happened.
    public let startedAt: Double
}

/// Recognizes a modifier key pressed and released on its own, once or twice.
///
/// Timer-free: a rule needs exactly one tap or exactly two, so nothing ever
/// waits to see whether another tap follows. State is fixed size, and time
/// comes only from event timestamps.
struct ModifierTapDetector: Sendable {
    /// A press held longer than this is not a tap.
    static let maximumHold = 0.25
    /// A second press later than this after the first release starts over.
    static let maximumGap = 0.3
    /// Keeps the limits inclusive despite rounding in the subtraction.
    private static let rounding = 0.000_001

    private enum Phase: UInt8 {
        case idle
        case held
        case released
    }

    private var phase = Phase.idle
    private var keyCode: UInt16 = 0
    private var completedTaps = 0
    /// When the current phase began, and when the whole gesture did.
    private var changedAt = 0.0
    private var startedAt = 0.0

    /// Feeds one modifier change. `requiredTaps` is what the rule on this key
    /// asks for, or nil when no rule uses it. Returns when the gesture started
    /// once it is complete.
    mutating func handle(_ event: ModifierInputEvent, requiredTaps: Int?) -> Double? {
        guard let requiredTaps, !event.otherModifierHeld else {
            reset()
            return nil
        }
        guard event.isDown else { return release(event, requiredTaps: requiredTaps) }
        let continues =
            phase == .released && keyCode == event.keyCode
            && Self.isWithin(Self.maximumGap, from: changedAt, to: event.timestamp)
        if !continues {
            completedTaps = 0
            startedAt = event.timestamp
        }
        phase = .held
        keyCode = event.keyCode
        changedAt = event.timestamp
        return nil
    }

    private mutating func release(_ event: ModifierInputEvent, requiredTaps: Int) -> Double? {
        guard phase == .held, keyCode == event.keyCode,
            Self.isWithin(Self.maximumHold, from: changedAt, to: event.timestamp)
        else {
            reset()
            return nil
        }
        completedTaps += 1
        guard completedTaps < requiredTaps else {
            defer { reset() }
            return startedAt
        }
        phase = .released
        changedAt = event.timestamp
        return nil
    }

    /// Any other input means the modifier was used as a modifier.
    mutating func reset() {
        phase = .idle
        completedTaps = 0
    }

    private static func isWithin(_ limit: Double, from start: Double, to end: Double) -> Bool {
        end >= start && end - start <= limit + rounding
    }
}
