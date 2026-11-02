import Foundation

public enum CompiledGesturePrimitive: Equatable, Sendable {
    case tap(maximumDuration: TimeInterval, maximumMovement: Double)
    case physicalClick(maximumDuration: TimeInterval, maximumMovement: Double)
    case hold(
        minimumDuration: TimeInterval,
        maximumMovement: Double,
        maximumDuration: TimeInterval
    )
    case translation(
        direction: GestureTranslationDirection,
        activationDistance: Double,
        minimumDirectionalAlignment: Double,
        maximumDuration: TimeInterval
    )
    case scale(
        direction: GestureScaleDirection,
        activationDelta: Double,
        maximumDuration: TimeInterval
    )
    case rotation(
        direction: GestureRotationDirection,
        activationRadians: Double,
        maximumDuration: TimeInterval
    )
    case zone(start: GestureSurfaceZone?, end: GestureSurfaceZone?)
    case contactSequence(releaseOrder: [Int], maximumDuration: TimeInterval)
    case shape(template: GestureShapeTemplate, maximumDuration: TimeInterval)

    var explicitConstraintCount: Int {
        switch self {
        case .tap, .physicalClick, .hold: 2
        case .translation: 4
        case .scale, .rotation, .contactSequence: 3
        case let .zone(start, end): (start == nil ? 0 : 1) + (end == nil ? 0 : 1)
        case .shape: 4
        }
    }

    var normalized: CompiledGesturePrimitive {
        switch self {
        case let .tap(duration, movement):
            let recognizer = TapGestureRecognizer(
                fingerCount: 3,
                maximumDuration: duration,
                maximumMovement: movement
            )
            return .tap(
                maximumDuration: recognizer.maximumDuration,
                maximumMovement: recognizer.maximumMovement
            )
        case let .physicalClick(duration, movement):
            let recognizer = PhysicalClickGestureRecognizer(
                fingerCount: 3,
                maximumMovement: movement,
                maximumDuration: duration
            )
            return .physicalClick(
                maximumDuration: recognizer.maximumDuration,
                maximumMovement: recognizer.maximumMovement
            )
        case let .hold(duration, movement, maximumDuration):
            let recognizer = HoldGestureRecognizer(
                fingerCount: 3,
                minimumDuration: duration,
                maximumMovement: movement,
                maximumDuration: maximumDuration
            )
            return .hold(
                minimumDuration: recognizer.minimumDuration,
                maximumMovement: recognizer.maximumMovement,
                maximumDuration: recognizer.maximumDuration
            )
        case let .translation(direction, distance, alignment, duration):
            let recognizer = TranslationGestureRecognizer(
                fingerCount: 3,
                direction: direction,
                activationDistance: distance,
                minimumDirectionalAlignment: alignment,
                maximumDuration: duration
            )
            return .translation(
                direction: direction,
                activationDistance: recognizer.activationDistance,
                minimumDirectionalAlignment: recognizer.minimumDirectionalAlignment,
                maximumDuration: recognizer.maximumDuration
            )
        case let .scale(direction, delta, duration):
            let recognizer = ScaleGestureRecognizer(
                fingerCount: 3,
                direction: direction,
                activationDelta: delta,
                maximumDuration: duration
            )
            return .scale(
                direction: direction,
                activationDelta: recognizer.activationDelta,
                maximumDuration: recognizer.maximumDuration
            )
        case let .rotation(direction, radians, duration):
            let recognizer = RotationGestureRecognizer(
                fingerCount: 3,
                direction: direction,
                activationRadians: radians,
                maximumDuration: duration
            )
            return .rotation(
                direction: direction,
                activationRadians: recognizer.activationRadians,
                maximumDuration: recognizer.maximumDuration
            )
        case .zone:
            return self
        case let .contactSequence(releaseOrder, duration):
            return .contactSequence(
                releaseOrder: releaseOrder,
                maximumDuration: boundedDuration(duration, default: 3)
            )
        case let .shape(template, duration):
            let recognizer = ShapeGestureRecognizer(
                fingerCount: 3,
                template: template,
                maximumDuration: duration
            )
            return .shape(
                template: template,
                maximumDuration: recognizer.maximumDuration
            )
        }
    }
}

public struct CompiledGestureStage: Equatable, Sendable {
    public let primitive: CompiledGesturePrimitive

    public init(primitive: CompiledGesturePrimitive) {
        self.primitive = primitive.normalized
    }
}

public enum CompiledGestureValidationError: Error, Equatable, Sendable {
    case unsupportedFingerRange
    case emptyName
    case duplicateIdentifier
    case tooManyGestures
    case emptyStageSequence
    case tooManyStages
}

public struct CompiledGesture: Identifiable, Equatable, Sendable {
    public static let maximumStageCount = 3

    public let id: UUID
    public let displayName: String
    public let fingerCountRange: ClosedRange<Int>
    public let initialZone: GestureSurfaceZone?
    public let primitive: CompiledGesturePrimitive
    public let stages: [CompiledGestureStage]
    public let userOrder: Int

    public var specificity: Int {
        stages.reduce(0) { $0 + $1.primitive.explicitConstraintCount }
            + max(stages.count - 1, 0) * 2
            + (fingerCountRange.lowerBound == fingerCountRange.upperBound ? 2 : 1)
            + (initialZone == nil || firstStageRequiresInitialZone ? 0 : 1)
    }

    /// Only a zone-bound, exact-count gesture can own an early keyboard
    /// reservation, so the arbiter always publishes such candidates.
    var canOwnEarlyReservation: Bool {
        initialZone != nil && fingerCountRange.lowerBound == fingerCountRange.upperBound
    }

    /// A first zone stage whose start is the gesture's initial zone already
    /// counts that constraint; counting the initial zone again would rank the
    /// same requirement twice.
    private var firstStageRequiresInitialZone: Bool {
        guard case let .zone(start, _) = primitive, let start else { return false }
        return start == initialZone
    }

    public init(
        id: UUID = UUID(),
        displayName: String,
        fingerCountRange: ClosedRange<Int>,
        initialZone: GestureSurfaceZone? = nil,
        primitive: CompiledGesturePrimitive,
        userOrder: Int = 0
    ) throws {
        try self.init(
            id: id,
            displayName: displayName,
            fingerCountRange: fingerCountRange,
            initialZone: initialZone,
            stages: [CompiledGestureStage(primitive: primitive)],
            userOrder: userOrder
        )
    }

    public init(
        id: UUID = UUID(),
        displayName: String,
        fingerCountRange: ClosedRange<Int>,
        initialZone: GestureSurfaceZone? = nil,
        stages: [CompiledGestureStage],
        userOrder: Int = 0
    ) throws {
        guard fingerCountRange.lowerBound >= GestureFrame.minimumContactCount,
            fingerCountRange.upperBound <= GestureFrame.maximumContactCount
        else {
            throw CompiledGestureValidationError.unsupportedFingerRange
        }
        guard !stages.isEmpty else { throw CompiledGestureValidationError.emptyStageSequence }
        guard stages.count <= Self.maximumStageCount else {
            throw CompiledGestureValidationError.tooManyStages
        }
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw CompiledGestureValidationError.emptyName }
        self.id = id
        self.displayName = trimmedName
        self.fingerCountRange = fingerCountRange
        self.initialZone = initialZone
        self.stages = stages.map { CompiledGestureStage(primitive: $0.primitive) }
        primitive = self.stages[0].primitive
        self.userOrder = min(max(userOrder, 0), 10_000)
    }
}

public struct CompiledGestureSnapshot: Equatable, Sendable {
    public static let maximumGestureCount = 64

    public let generation: UInt64
    public let gestures: [CompiledGesture]
    private let gesturesByFingerCount: [Int: [CompiledGesture]]

    public init(generation: UInt64, gestures: [CompiledGesture]) throws {
        guard gestures.count <= Self.maximumGestureCount else {
            throw CompiledGestureValidationError.tooManyGestures
        }
        guard Set(gestures.map(\.id)).count == gestures.count else {
            throw CompiledGestureValidationError.duplicateIdentifier
        }
        self.generation = generation
        self.gestures = gestures.sorted(by: Self.precedes)
        var index: [Int: [CompiledGesture]] = [:]
        for fingerCount in GestureFrame.supportedContactCounts {
            index[fingerCount] = self.gestures.filter {
                $0.fingerCountRange.contains(fingerCount)
            }
        }
        gesturesByFingerCount = index
    }

    public static let empty = CompiledGestureSnapshot(
        generation: 0,
        gestures: [],
        gesturesByFingerCount: [:]
    )

    public func candidates(
        fingerCount: Int,
        initialZone: GestureSurfaceZone
    ) -> [CompiledGesture] {
        (gesturesByFingerCount[fingerCount] ?? []).filter {
            $0.initialZone == nil || $0.initialZone == initialZone
        }
    }

    /// Constant-time fast path used by the input engine before it allocates a
    /// feature session for a new contact lifecycle.
    public func hasCandidates(fingerCount: Int) -> Bool {
        !(gesturesByFingerCount[fingerCount]?.isEmpty ?? true)
    }

    private static func precedes(_ lhs: CompiledGesture, _ rhs: CompiledGesture) -> Bool {
        if lhs.specificity != rhs.specificity { return lhs.specificity > rhs.specificity }
        if lhs.userOrder != rhs.userOrder { return lhs.userOrder < rhs.userOrder }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private init(
        generation: UInt64,
        gestures: [CompiledGesture],
        gesturesByFingerCount: [Int: [CompiledGesture]]
    ) {
        self.generation = generation
        self.gestures = gestures
        self.gesturesByFingerCount = gesturesByFingerCount
    }
}
