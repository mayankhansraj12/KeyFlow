import Foundation

/// Preserves the qualified fixed recognizer path that drives KeyFlow's
/// built-in gestures. Custom gestures run on their own feature pipeline in
/// `CustomGestureRuntimeEngine`, so this adapter extracts no features.
public struct GestureEngineCompatibilityAdapter: Sendable {
    private var fixedRecognizer: MultifingerGestureRecognizer

    public init(thresholds: GestureRecognitionThresholds = .productionDefault) {
        fixedRecognizer = MultifingerGestureRecognizer(thresholds: thresholds)
    }

    public mutating func reset() {
        fixedRecognizer.reset()
    }

    public mutating func cancel() -> GestureRecognitionEvent? {
        fixedRecognizer.cancel()
    }

    public mutating func suppressUntilRelease() -> GestureRecognitionEvent? {
        fixedRecognizer.suppressUntilRelease()
    }

    public mutating func setContinuousConsumers(_ consumers: ContinuousGestureConsumers) {
        fixedRecognizer.setContinuousConsumers(consumers)
    }

    public mutating func process(
        points: [TouchSample],
        timestamp: TimeInterval,
        verticalResponseMilliseconds: Int = 0
    ) -> [GestureRecognitionEvent] {
        fixedRecognizer.process(
            points: points,
            timestamp: timestamp,
            verticalResponseMilliseconds: verticalResponseMilliseconds
        )
    }
}
