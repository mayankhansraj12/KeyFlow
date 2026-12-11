import Foundation

/// The finger counts whose continuous built-in gestures have a runtime consumer.
/// The fixed recognizer commits to an axis only for these counts, so a tap with a
/// little drift on a count nothing scrolls or switches with remains a tap.
public struct ContinuousGestureConsumers: Equatable, Sendable {
    public static let supportedVerticalFingerCounts: Set<Int> = [3, 4, 5]
    /// Horizontal events carry no finger count; only the four-finger switcher exists.
    public static let supportedHorizontalFingerCounts: Set<Int> = [4]

    /// Every count the recognizer can track: the behaviour before consumers existed.
    public static let all = Self(
        verticalFingerCounts: supportedVerticalFingerCounts,
        horizontalFingerCounts: supportedHorizontalFingerCounts
    )

    public let verticalFingerCounts: Set<Int>
    public let horizontalFingerCounts: Set<Int>

    public init(verticalFingerCounts: Set<Int>, horizontalFingerCounts: Set<Int>) {
        self.verticalFingerCounts = verticalFingerCounts.intersection(Self.supportedVerticalFingerCounts)
        self.horizontalFingerCounts = horizontalFingerCounts.intersection(Self.supportedHorizontalFingerCounts)
    }

    /// Consumers implied by the built-in triggers that have an enabled mapping, for
    /// example `RuntimeSnapshot.gestureMappings.keys`.
    public init(mappedTriggers: some Sequence<TriggerKind>) {
        var vertical: Set<Int> = []
        var horizontal: Set<Int> = []
        for trigger in mappedTriggers {
            switch trigger {
            case .threeFingerSwipeUp, .threeFingerSwipeDown: vertical.insert(3)
            case .fourFingerSwipeUp, .fourFingerSwipeDown: vertical.insert(4)
            case .fiveFingerSwipeUp, .fiveFingerSwipeDown: vertical.insert(5)
            case .fourFingerHorizontalSwipe: horizontal.insert(4)
            default: break
            }
        }
        self.init(verticalFingerCounts: vertical, horizontalFingerCounts: horizontal)
    }
}
