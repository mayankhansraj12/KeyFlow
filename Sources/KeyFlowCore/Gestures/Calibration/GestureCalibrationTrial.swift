import Foundation

public enum GestureCalibrationTrialKind: String, Codable, CaseIterable, Sendable {
    case neutralContacts
    case tap
    case physicalClick
    case verticalSweep
    case horizontalSweep
    case diagonalRejection
    case stillnessRejection

    public var isNegativeControl: Bool {
        self == .diagonalRejection || self == .stillnessRejection || self == .neutralContacts
    }
}

public enum GestureCalibrationDirection: String, Codable, CaseIterable, Sendable {
    case up
    case down
    case left
    case right
    case diagonalUpLeft
    case diagonalUpRight
    case diagonalDownLeft
    case diagonalDownRight
}

public enum GestureCalibrationTrialValidationError: Error, Equatable, Sendable {
    case unsupportedFingerCount(Int)
    case invalidAttempt(Int)
    case invalidMaximumDuration(TimeInterval)
}

public struct GestureCalibrationTrial: Identifiable, Equatable, Sendable {
    public static let maximumAttempt = 3
    public static let maximumDurationLimit: TimeInterval = 8
    public static let verticalResponseLimit = 0...500

    public let id: UUID
    public let kind: GestureCalibrationTrialKind
    public let expectedFingerCount: Int
    public let direction: GestureCalibrationDirection?
    public let attempt: Int
    /// Measured from the first frame that reaches the expected contact count.
    public let maximumDuration: TimeInterval
    /// The live volume response delay, so capture and replay commit vertical
    /// movement exactly when the production engine would.
    public let verticalResponseMilliseconds: Int

    public init(
        id: UUID = UUID(),
        kind: GestureCalibrationTrialKind,
        expectedFingerCount: Int,
        direction: GestureCalibrationDirection? = nil,
        attempt: Int = 1,
        maximumDuration: TimeInterval = 8,
        verticalResponseMilliseconds: Int = 0
    ) throws {
        guard GestureFrame.supportedContactCounts.contains(expectedFingerCount) else {
            throw GestureCalibrationTrialValidationError.unsupportedFingerCount(expectedFingerCount)
        }
        guard (1...Self.maximumAttempt).contains(attempt) else {
            throw GestureCalibrationTrialValidationError.invalidAttempt(attempt)
        }
        guard maximumDuration.isFinite, maximumDuration > 0, maximumDuration <= Self.maximumDurationLimit else {
            throw GestureCalibrationTrialValidationError.invalidMaximumDuration(maximumDuration)
        }
        self.id = id
        self.kind = kind
        self.expectedFingerCount = expectedFingerCount
        self.direction = direction
        self.attempt = attempt
        self.maximumDuration = maximumDuration
        self.verticalResponseMilliseconds = min(
            max(verticalResponseMilliseconds, Self.verticalResponseLimit.lowerBound),
            Self.verticalResponseLimit.upperBound
        )
    }

    public func retry() throws -> GestureCalibrationTrial {
        try GestureCalibrationTrial(
            id: id,
            kind: kind,
            expectedFingerCount: expectedFingerCount,
            direction: direction,
            attempt: attempt + 1,
            maximumDuration: maximumDuration,
            verticalResponseMilliseconds: verticalResponseMilliseconds
        )
    }
}

/// One contact's position relative to its frame centroid. `slot` is the order in
/// which the contact first landed during the trial, never a hardware identifier.
public struct CalibrationContactOffset: Equatable, Sendable {
    public static let maximumCount = 5

    public let slot: Int
    public let x: Double
    public let y: Double

    public init(slot: Int, x: Double, y: Double) {
        self.slot = slot
        self.x = x
        self.y = y
    }
}

public struct CalibrationFrameMetric: Equatable, Sendable {
    public let elapsed: TimeInterval
    public let contactCount: Int
    public let centroidX: Double
    public let centroidY: Double
    public let centroidDeltaX: Double
    public let centroidDeltaY: Double
    public let maximumContactDisplacement: Double
    public let contactSpread: Double
    /// Bounded, derived per-contact geometry for faithful replay and per-contact
    /// noise. Empty when a producer could not attribute contacts.
    public let contacts: [CalibrationContactOffset]

    public init(
        elapsed: TimeInterval,
        contactCount: Int,
        centroidX: Double,
        centroidY: Double,
        centroidDeltaX: Double,
        centroidDeltaY: Double,
        maximumContactDisplacement: Double,
        contactSpread: Double,
        contacts: [CalibrationContactOffset] = []
    ) {
        self.elapsed = elapsed
        self.contactCount = contactCount
        self.centroidX = centroidX
        self.centroidY = centroidY
        self.centroidDeltaX = centroidDeltaX
        self.centroidDeltaY = centroidDeltaY
        self.maximumContactDisplacement = maximumContactDisplacement
        self.contactSpread = contactSpread
        self.contacts = Array(contacts.prefix(CalibrationContactOffset.maximumCount))
    }

    public var hasFiniteGeometry: Bool {
        elapsed.isFinite && centroidX.isFinite && centroidY.isFinite
            && centroidDeltaX.isFinite && centroidDeltaY.isFinite
            && maximumContactDisplacement.isFinite && contactSpread.isFinite
            && contacts.allSatisfy { $0.x.isFinite && $0.y.isFinite }
    }
}

public struct GestureCalibrationObservedEvent: Equatable, Sendable {
    public let elapsed: TimeInterval
    public let event: GestureRecognitionEvent

    public init(elapsed: TimeInterval, event: GestureRecognitionEvent) {
        self.elapsed = elapsed
        self.event = event
    }
}

public enum GestureCalibrationMeasurementError: Error, Equatable, Sendable {
    case tooManyFrames(Int)
    case tooManyEvents(Int)
}

public struct GestureCalibrationMeasurement: Equatable, Sendable {
    /// Includes the release frame, which capture always reserves room for.
    public static let maximumFrameCount = 480
    /// Covers several seconds of per-frame vertical updates; capture reserves the
    /// last slots for terminal release events.
    public static let maximumEventCount = 160

    public let trial: GestureCalibrationTrial
    public let frames: [CalibrationFrameMetric]
    public let observedEvents: [GestureCalibrationObservedEvent]
    public let identityStayedStable: Bool
    public let physicalMouseDownCount: Int
    public let physicalMouseUpCount: Int
    public let timedOut: Bool
    /// The bounded frame or event buffer filled before the gesture ended.
    public let overflowed: Bool

    public init(
        trial: GestureCalibrationTrial,
        frames: [CalibrationFrameMetric],
        observedEvents: [GestureCalibrationObservedEvent] = [],
        identityStayedStable: Bool = true,
        physicalMouseDownCount: Int = 0,
        physicalMouseUpCount: Int = 0,
        timedOut: Bool = false,
        overflowed: Bool = false
    ) throws {
        guard frames.count <= Self.maximumFrameCount else {
            throw GestureCalibrationMeasurementError.tooManyFrames(frames.count)
        }
        guard observedEvents.count <= Self.maximumEventCount else {
            throw GestureCalibrationMeasurementError.tooManyEvents(observedEvents.count)
        }
        self.trial = trial
        self.frames = frames
        self.observedEvents = observedEvents
        self.identityStayedStable = identityStayedStable
        self.physicalMouseDownCount = physicalMouseDownCount
        self.physicalMouseUpCount = physicalMouseUpCount
        self.timedOut = timedOut
        self.overflowed = overflowed
    }

    public var activeFrames: ArraySlice<CalibrationFrameMetric> {
        frames.prefix { $0.contactCount > 0 }
    }

    public var expectedContactFrames: [CalibrationFrameMetric] {
        activeFrames.filter { $0.contactCount == trial.expectedFingerCount }
    }

    public var endedWithFullRelease: Bool {
        frames.last?.contactCount == 0
    }

    /// Time from the first expected-count frame to the last recorded frame, so a
    /// resting pointer finger before the gesture never counts against the trial.
    public var expectedContactDuration: TimeInterval? {
        guard let first = expectedContactFrames.first, let last = frames.last else { return nil }
        return max(last.elapsed - first.elapsed, 0)
    }
}
