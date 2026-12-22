/// A keyboard event reduced to what trigger matching needs. The event tap
/// builds one from a `CGEvent`; tests build them directly.
public struct KeyInputEvent: Equatable, Sendable {
    public enum Phase: UInt8, Sendable {
        case down
        case up
    }

    public var phase: Phase
    public var keyCode: UInt16
    public var modifiers: ModifierKeys
    public var isRepeat: Bool
    /// Seconds on a monotonic clock, such as system uptime.
    public var timestamp: Double

    public init(phase: Phase, keyCode: UInt16, modifiers: ModifierKeys = [], isRepeat: Bool = false, timestamp: Double)
    {
        self.phase = phase
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.isRepeat = isRepeat
        self.timestamp = timestamp
    }
}

/// What the event tap does with one keyboard event. Fixed size, so returning
/// it from the tap callback never allocates.
public struct KeyInputDecision: Equatable, Sendable {
    public enum Disposition: UInt8, Sendable {
        case passThrough
        case swallow
    }

    public enum Signal: UInt8, Sendable {
        case none
        case emergencyPause
        /// Hyper was tapped on its own: send its tap action (Escape).
        case hyperTap
        /// A key pressed with Hyper had no shortcut; it was swallowed anyway.
        case unmatchedHyperKey
    }

    public var disposition: Disposition
    /// The position in `RuntimeSnapshot.keyboardMappings` of the rule to run.
    public var firedRuleIndex: Int32?
    /// The position of a repeat-while-held rule whose keys are still down. The
    /// rule already fired, so only its keys are pressed again.
    public var repeatedRuleIndex: Int32?
    public var signal: Signal

    public init(
        disposition: Disposition,
        firedRuleIndex: Int32? = nil,
        repeatedRuleIndex: Int32? = nil,
        signal: Signal = .none
    ) {
        self.disposition = disposition
        self.firedRuleIndex = firedRuleIndex
        self.repeatedRuleIndex = repeatedRuleIndex
        self.signal = signal
    }

    public static let passThrough = KeyInputDecision(disposition: .passThrough)
    public static let swallow = KeyInputDecision(disposition: .swallow)
}
