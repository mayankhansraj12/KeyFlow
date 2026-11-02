import Foundation

public enum GestureEngineState: String, Codable, Equatable, Sendable {
    case idle
    case possible
    case committed
    case ended
    case cancelled
}

public enum GestureSessionCancellationReason: Equatable, Sendable {
    case explicitCancellation
    case invalidFrame(GestureFrameValidationError)
    case extractionFailed(GestureFeatureExtractionError)
    case unsupportedContactCount(Int)
    case generationMismatch
}

public enum GestureSessionUpdate: Equatable, Sendable {
    case possible(GestureFeatureVector)
    case ended(GestureFeatureVector)
    case cancelled(GestureSessionCancellationReason)
    case lockedUntilRelease
}

public struct GestureSession: Sendable {
    public let id: UUID
    public let generation: UInt64
    public let fingerCount: Int
    public private(set) var state: GestureEngineState = .possible

    private var extractor: GestureFeatureExtractor
    private var isLockedUntilRelease = false

    /// - Parameter surfaceAspectRatio: physical width divided by height of the
    ///   touch surface, forwarded to `GestureFeatureExtractor`.
    public init(
        id: UUID = UUID(),
        generation: UInt64,
        initialFrame: GestureFrame,
        surfaceAspectRatio: Double = GestureSurfaceAspect.square
    ) throws(GestureFeatureExtractionError) {
        guard GestureFrame.supportedContactCounts.contains(initialFrame.contacts.count) else {
            throw GestureFeatureExtractionError.unsupportedInitialContactCount(initialFrame.contacts.count)
        }
        self.id = id
        self.generation = generation
        fingerCount = initialFrame.contacts.count
        extractor = try GestureFeatureExtractor(
            initialFrame: initialFrame,
            surfaceAspectRatio: surfaceAspectRatio
        )
    }

    public mutating func update(with frame: GestureFrame) -> GestureSessionUpdate {
        if isLockedUntilRelease {
            if frame.contacts.isEmpty { state = .cancelled }
            return .lockedUntilRelease
        }
        do throws(GestureFeatureExtractionError) {
            let vector = try extractor.update(with: frame)
            if frame.contacts.isEmpty {
                state = .ended
                return .ended(vector)
            }
            return .possible(vector)
        } catch {
            state = .cancelled
            isLockedUntilRelease = !frame.contacts.isEmpty
            return .cancelled(.extractionFailed(error))
        }
    }

    public mutating func cancel() -> GestureSessionUpdate {
        state = .cancelled
        isLockedUntilRelease = true
        return .cancelled(.explicitCancellation)
    }
}
