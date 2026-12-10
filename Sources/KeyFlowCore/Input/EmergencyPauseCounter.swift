/// Counts plain Escape presses. Five within two seconds asks KeyFlow to pause
/// everything. Only the last five timestamps are kept, in memory.
public struct EmergencyPauseCounter: Sendable {
    public static let requiredPresses = 5
    public static let window: Double = 2.0
    public static let escapeKeyCode: UInt16 = 53

    private var times: (Double, Double, Double, Double, Double) = (0, 0, 0, 0, 0)
    private var count = 0
    private var next = 0

    public init() {}

    /// Records a non-repeat key press and returns true when it completes the
    /// fifth Escape within the window. Any other key starts the count over.
    public mutating func record(keyCode: UInt16, modifiers: ModifierKeys, timestamp: Double) -> Bool {
        guard keyCode == Self.escapeKeyCode, modifiers.intersection(.supportedMask).isEmpty else {
            reset()
            return false
        }
        set(timestamp, at: next)
        next = (next + 1) % Self.requiredPresses
        count = min(count + 1, Self.requiredPresses)
        guard count == Self.requiredPresses else { return false }
        // The oldest of the five is the slot about to be overwritten.
        let oldest = value(at: next)
        guard timestamp - oldest <= Self.window else { return false }
        reset()
        return true
    }

    public mutating func reset() {
        count = 0
        next = 0
    }

    private func value(at index: Int) -> Double {
        switch index {
        case 0: times.0
        case 1: times.1
        case 2: times.2
        case 3: times.3
        default: times.4
        }
    }

    private mutating func set(_ value: Double, at index: Int) {
        switch index {
        case 0: times.0 = value
        case 1: times.1 = value
        case 2: times.2 = value
        case 3: times.3 = value
        default: times.4 = value
        }
    }
}
