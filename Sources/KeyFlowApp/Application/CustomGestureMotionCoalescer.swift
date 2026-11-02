import Foundation
import KeyFlowCore

struct CustomGestureMotionCoalescer {
    static let maximumUpdatesPerSecond = 60

    private let minimumInterval: TimeInterval
    private var lastTimestamp: TimeInterval?
    private var lastTranslation: NormalizedVector?

    init(maximumUpdatesPerSecond: Int = maximumUpdatesPerSecond) {
        let boundedRate = min(max(maximumUpdatesPerSecond, 1), Self.maximumUpdatesPerSecond)
        minimumInterval = 1 / Double(boundedRate)
    }

    mutating func begin(_ motion: CustomGestureRuntimeMotion) -> CustomGestureRuntimeMotion {
        lastTimestamp = motion.timestamp
        lastTranslation = motion.translation
        return motion.replacingDelta(.zero)
    }

    mutating func changed(
        _ motion: CustomGestureRuntimeMotion
    ) -> CustomGestureRuntimeMotion? {
        guard let lastTimestamp, motion.timestamp >= lastTimestamp else {
            return begin(motion)
        }
        guard motion.timestamp - lastTimestamp + 0.000_000_001 >= minimumInterval else {
            return nil
        }
        return publish(motion)
    }

    mutating func finish(_ motion: CustomGestureRuntimeMotion) -> CustomGestureRuntimeMotion {
        publish(motion)
    }

    mutating func reset() {
        lastTimestamp = nil
        lastTranslation = nil
    }

    private mutating func publish(
        _ motion: CustomGestureRuntimeMotion
    ) -> CustomGestureRuntimeMotion {
        let previous = lastTranslation ?? motion.translation
        let delta = NormalizedVector(
            x: motion.translation.x - previous.x,
            y: motion.translation.y - previous.y
        )
        lastTimestamp = motion.timestamp
        lastTranslation = motion.translation
        return motion.replacingDelta(delta)
    }
}
