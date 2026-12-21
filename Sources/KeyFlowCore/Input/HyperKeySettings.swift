/// Hyper Key: Caps Lock becomes a modifier of its own, so ✦ shortcuts never
/// clash with an app's. Stored with the application preferences (schema 28).
public struct HyperKeySettings: Codable, Equatable, Sendable {
    /// Caps Lock is reported as F18 while Hyper Key is on.
    public static let keyCode: UInt16 = 79
    public static let capsLockKeyCode: UInt16 = 57
    /// A press shorter than this, with no other key, is a tap.
    public static let tapTerm: Double = 0.25

    public var isEnabled: Bool
    /// A tap of Caps Lock on its own sends Escape.
    public var tapSendsEscape: Bool

    public init(isEnabled: Bool = false, tapSendsEscape: Bool = true) {
        self.isEnabled = isEnabled
        self.tapSendsEscape = tapSendsEscape
    }

    public static let `default` = HyperKeySettings()

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case tapSendsEscape
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        tapSendsEscape = try container.decodeIfPresent(Bool.self, forKey: .tapSendsEscape) ?? true
    }
}

/// Timer-free Hyper state: held or not, since when, and whether another key
/// was pressed meanwhile. Time comes only from event timestamps.
struct HyperKeyState: Sendable {
    private(set) var isHeld = false
    private var downAt: Double = 0
    private var interrupted = false

    /// Hyper pressed. Repeats keep the original press time.
    mutating func press(at time: Double, isRepeat: Bool) {
        guard !isRepeat || !isHeld else { return }
        isHeld = true
        downAt = time
        interrupted = false
    }

    /// Hyper released; true when it was a tap.
    mutating func release(at time: Double) -> Bool {
        defer { reset() }
        return isHeld && !interrupted && time - downAt <= HyperKeySettings.tapTerm && time >= downAt
    }

    mutating func interrupt() {
        interrupted = true
    }

    mutating func reset() {
        isHeld = false
        interrupted = false
    }
}
