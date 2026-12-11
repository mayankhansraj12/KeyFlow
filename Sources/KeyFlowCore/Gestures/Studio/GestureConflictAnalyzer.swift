import Foundation

public enum GestureConflictSeverity: Int, Codable, Comparable, Sendable {
    case qualified = 0
    case allowedWithWarning = 1
    case needsChange = 2
    case blocked = 3

    public static func < (lhs: GestureConflictSeverity, rhs: GestureConflictSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum GestureReservationOwner: Equatable, Sendable {
    case keyFlowFixed(String)
    case macOS(String)
}

public enum GestureReservationFamily: Equatable, Sendable {
    case tap
    case physicalClick
    case horizontalTranslation
    case verticalTranslation
    case anyTranslation
    case scale
    case rotation
}

public struct GestureReservation: Equatable, Sendable {
    public let owner: GestureReservationOwner
    public let fingerCount: Int
    public let family: GestureReservationFamily

    public init(
        owner: GestureReservationOwner,
        fingerCount: Int,
        family: GestureReservationFamily
    ) {
        self.owner = owner
        self.fingerCount = boundedFingerCount(fingerCount)
        self.family = family
    }
}

public struct GestureConflict: Equatable, Sendable {
    public let identity: String
    public let severity: GestureConflictSeverity
    public let otherGestureID: UUID?
    public let title: String
    public let explanation: String
    public let suggestion: String

    public init(
        identity: String? = nil,
        severity: GestureConflictSeverity,
        otherGestureID: UUID?,
        title: String,
        explanation: String,
        suggestion: String
    ) {
        self.identity = identity ?? otherGestureID.map { "gesture:\($0.uuidString)" } ?? "\(title):\(explanation)"
        self.severity = severity
        self.otherGestureID = otherGestureID
        self.title = title
        self.explanation = explanation
        self.suggestion = suggestion
    }
}

public struct GestureConflictReport: Equatable, Sendable {
    public let conflicts: [GestureConflict]

    public init(conflicts: [GestureConflict]) {
        self.conflicts = conflicts
    }

    public var outcome: GestureConflictSeverity {
        conflicts.map(\.severity).max() ?? .qualified
    }

    /// Removes conflicts that were already present at the same or a higher
    /// severity before an existing definition was edited. This lets an edit
    /// preserve legacy state without hiding any newly introduced risk.
    public func introduced(comparedTo baseline: GestureConflictReport?) -> GestureConflictReport {
        guard let baseline else { return self }
        return GestureConflictReport(
            conflicts: conflicts.filter { conflict in
                !baseline.conflicts.contains {
                    $0.identity == conflict.identity && $0.severity >= conflict.severity
                }
            }
        )
    }
}

public enum GestureConflictAnalyzer {
    /// Built-in swipes accept motion within this alignment of their axis. It
    /// is derived from the loosest axis-dominance ratio calibration allows, so
    /// a reservation check never assumes the built-in is stricter than it is.
    static let builtInAxisAlignment: Double = {
        let ratio = GestureRecognitionThresholds.Limits.axisDominanceRatio.lowerBound
        return ratio / sqrt(1 + ratio * ratio)
    }()

    /// - Parameter surfaceAspectRatio: width ÷ height of the trackpad the
    ///   gestures run on, used to compare movement limits (physical) with
    ///   swipe activation distances (normalized). Saved definitions do not
    ///   record it, so callers pass the ratio of the candidate's recording when
    ///   they have one. The square default never misses a real overlap on a
    ///   trackpad at least as wide as it is tall: there a swipe needs at least
    ///   as much physical travel as on a square surface.
    public static func analyze(
        _ gesture: CompiledGesture,
        customGestures: [CompiledGesture],
        reservations: [GestureReservation],
        surfaceAspectRatio: Double = GestureSurfaceAspect.square
    ) -> GestureConflictReport {
        let aspectRatio = GestureSurfaceAspect.bounded(surfaceAspectRatio)
        var conflicts: [GestureConflict] = []
        for other in customGestures where other.id != gesture.id {
            guard fingerRangesOverlap(gesture.fingerCountRange, other.fingerCountRange),
                zonesOverlap(gesture.initialZone, other.initialZone)
            else { continue }
            let overlap = stageSequenceOverlap(gesture.stages, other.stages, aspectRatio: aspectRatio)
            guard overlap != .disjoint else { continue }
            conflicts.append(customConflict(gesture, other, overlap: overlap))
        }
        var reservationIdentities: Set<String> = []
        for reservation in reservations
        where gesture.fingerCountRange.contains(reservation.fingerCount)
            && gesture.stages.contains(where: { overlaps($0.primitive, reservation.family) })
        {
            let conflict = reservationConflict(reservation)
            guard reservationIdentities.insert(conflict.identity).inserted else { continue }
            conflicts.append(conflict)
        }
        return GestureConflictReport(conflicts: conflicts.sorted(by: conflictPrecedes))
    }

    private static func customConflict(
        _ gesture: CompiledGesture,
        _ other: CompiledGesture,
        overlap: StageSequenceOverlap
    ) -> GestureConflict {
        let indistinguishable =
            overlap == .proven
            && gesture.stages == other.stages
            && gesture.initialZone == other.initialZone
            && gesture.fingerCountRange == other.fingerCountRange
        let severity: GestureConflictSeverity =
            switch overlap {
            case .proven: indistinguishable ? .blocked : .needsChange
            case .possible, .sharedPrefix, .disjoint: .allowedWithWarning
            }
        let title =
            switch overlap {
            case .proven: indistinguishable ? "Indistinguishable gesture" : "Overlapping gesture"
            case .possible, .sharedPrefix, .disjoint: "Possible interaction"
            }
        let explanation =
            switch overlap {
            case .proven:
                "\(gesture.displayName) can match the same contact sequence as \(other.displayName)."
            case .sharedPrefix:
                "\(gesture.displayName) and \(other.displayName) begin with the same stages, so the longer sequence holds back the shorter gesture until it completes or fails."
            case .possible, .disjoint:
                "\(gesture.displayName) and \(other.displayName) use different recognizers, but both may remain possible during part of the same contact sequence."
            }
        return GestureConflict(
            identity: "custom:\(other.id.uuidString)",
            severity: severity,
            otherGestureID: other.id,
            title: title,
            explanation: explanation,
            suggestion: overlap == .proven
                ? "Change the finger count, start zone, direction, or recognition sensitivity."
                : "This does not block saving. Verify both gestures in Test Lab if they feel similar in use."
        )
    }

    private static func reservationConflict(_ reservation: GestureReservation) -> GestureConflict {
        switch reservation.owner {
        case let .keyFlowFixed(name):
            GestureConflict(
                identity: "fixed:\(name):\(reservation.fingerCount):\(reservation.family)",
                severity: .blocked,
                otherGestureID: nil,
                title: "Used by KeyFlow",
                explanation: "This overlaps the fixed \(name) gesture.",
                suggestion: "Choose another finger count, zone, or movement direction."
            )
        case let .macOS(name):
            GestureConflict(
                identity: "macos:\(name):\(reservation.fingerCount):\(reservation.family)",
                severity: .allowedWithWarning,
                otherGestureID: nil,
                title: "May overlap macOS",
                explanation: "macOS may also recognize this as \(name).",
                suggestion: "Use late suppression or choose a narrower start zone."
            )
        }
    }

    private static func fingerRangesOverlap(
        _ lhs: ClosedRange<Int>,
        _ rhs: ClosedRange<Int>
    ) -> Bool {
        lhs.overlaps(rhs)
    }

    private static func zonesOverlap(
        _ lhs: GestureSurfaceZone?,
        _ rhs: GestureSurfaceZone?
    ) -> Bool {
        lhs == nil || rhs == nil || lhs == rhs
    }

    private enum PrimitiveOverlap: Equatable {
        case disjoint
        case possible
        case proven
    }

    private enum StageSequenceOverlap: Equatable {
        case disjoint
        case possible
        /// One stage sequence is a strict prefix of the other.
        case sharedPrefix
        case proven
    }

    /// Compares complete stage sequences. Every aligned stage must be able to
    /// overlap; when one sequence continues after the other ends, the shorter
    /// gesture is only held back, never indistinguishable.
    private static func stageSequenceOverlap(
        _ lhs: [CompiledGestureStage],
        _ rhs: [CompiledGestureStage],
        aspectRatio: Double
    ) -> StageSequenceOverlap {
        var isProven = true
        for (left, right) in zip(lhs, rhs) {
            switch primitiveOverlap(left.primitive, right.primitive, aspectRatio: aspectRatio) {
            case .disjoint: return .disjoint
            case .possible: isProven = false
            case .proven: break
            }
        }
        if lhs.count != rhs.count { return .sharedPrefix }
        return isProven ? .proven : .possible
    }

    private static func primitiveOverlap(
        _ lhs: CompiledGesturePrimitive,
        _ rhs: CompiledGesturePrimitive,
        aspectRatio: Double
    ) -> PrimitiveOverlap {
        switch (lhs, rhs) {
        case let (.translation(left, _, leftAlignment, _), .translation(right, _, rightAlignment, _)):
            return directionsOverlap(
                left,
                minimumAlignment: leftAlignment,
                right,
                minimumAlignment: rightAlignment
            ) ? .proven : .disjoint
        case let (.scale(left, _, _), .scale(right, _, _)):
            return left == right ? .proven : .disjoint
        case let (.rotation(left, _, _), .rotation(right, _, _)):
            return left == right ? .proven : .disjoint
        case let (.contactSequence(left, _), .contactSequence(right, _)):
            return left == right ? .proven : .disjoint
        case let (.shape(left, _), .shape(right, _)):
            guard left.isScaleInvariant == right.isScaleInvariant,
                left.isRotationInvariant == right.isRotationInvariant
            else {
                // Templates using different canonical coordinate spaces cannot
                // be proved equivalent from their persisted points alone. The
                // runtime arbiter still resolves an actual shared match.
                return .possible
            }
            return GestureShapeMatcher.templatesCanOverlap(left, right) ? .proven : .disjoint
        case let (.tap(tapDuration, _), .hold(holdDuration, _, _)),
            let (.hold(holdDuration, _, _), .tap(tapDuration, _)):
            // A steady contact released after the hold commits but before the
            // tap expires satisfies both. Both movement limits are positive,
            // so a still enough contact always fits within them.
            return holdDuration <= tapDuration ? .proven : .disjoint
        case (.tap, .contactSequence), (.contactSequence, .tap), (.physicalClick, .contactSequence),
            (.contactSequence, .physicalClick), (.hold, .contactSequence), (.contactSequence, .hold):
            // A stationary contact released one finger at a time in the
            // configured order satisfies both; only lift timing separates
            // them, which static thresholds cannot prove.
            return .possible
        case let (.tap(_, movement), .translation(direction, distance, alignment, _)),
            let (.translation(direction, distance, alignment, _), .tap(_, movement)):
            let travel = GestureTravelConversion.minimumPhysicalTravel(
                activationDistance: distance,
                direction: direction,
                minimumAlignment: alignment,
                aspectRatio: aspectRatio
            )
            return travel <= movement ? .proven : .disjoint
        case let (.hold(minimumDuration, movement, _), .translation(direction, distance, alignment, maximumDuration)),
            let (.translation(direction, distance, alignment, maximumDuration), .hold(minimumDuration, movement, _)):
            let travel = GestureTravelConversion.minimumPhysicalTravel(
                activationDistance: distance,
                direction: direction,
                minimumAlignment: alignment,
                aspectRatio: aspectRatio
            )
            return travel <= movement && minimumDuration <= maximumDuration ? .proven : .disjoint
        case (.tap, .physicalClick), (.physicalClick, .tap), (.hold, .physicalClick),
            (.physicalClick, .hold):
            return .disjoint
        case (.tap, .tap), (.physicalClick, .physicalClick), (.hold, .hold), (.zone, _), (_, .zone):
            return .proven
        default:
            // Different recognizer families can coexist in the same physical
            // contact lifecycle, but static thresholds cannot prove that they
            // will both commit. Runtime replay remains the authority.
            return .possible
        }
    }

    private static func directionsOverlap(
        _ lhs: GestureTranslationDirection,
        minimumAlignment lhsAlignment: Double,
        _ rhs: GestureTranslationDirection,
        minimumAlignment rhsAlignment: Double
    ) -> Bool {
        let maximumSeparation = acos(lhsAlignment) + acos(rhsAlignment)
        let minimumDotProduct = cos(maximumSeparation)
        return directionVectors(lhs).contains { left in
            directionVectors(rhs).contains { right in
                left.x * right.x + left.y * right.y >= minimumDotProduct
            }
        }
    }

    private static func directionVectors(
        _ direction: GestureTranslationDirection
    ) -> [(x: Double, y: Double)] {
        let diagonal = 1 / sqrt(2.0)
        return switch direction {
        case .left: [(-1, 0)]
        case .right: [(1, 0)]
        case .up: [(0, 1)]
        case .down: [(0, -1)]
        case .upperLeft: [(-diagonal, diagonal)]
        case .upperRight: [(diagonal, diagonal)]
        case .lowerLeft: [(-diagonal, -diagonal)]
        case .lowerRight: [(diagonal, -diagonal)]
        case .horizontal: [(-1, 0), (1, 0)]
        case .vertical: [(0, -1), (0, 1)]
        case .any:
            [
                (-1, 0), (1, 0), (0, -1), (0, 1),
                (-diagonal, diagonal), (diagonal, diagonal),
                (-diagonal, -diagonal), (diagonal, -diagonal),
            ]
        }
    }

    /// Built-in and macOS gestures are matched by direction cones, so a
    /// diagonal custom swipe whose accepted cone reaches an axis overlaps a
    /// built-in swipe on that axis.
    private static func overlaps(
        _ primitive: CompiledGesturePrimitive,
        _ family: GestureReservationFamily
    ) -> Bool {
        switch (primitive, family) {
        case (.tap, .tap): true
        case (.contactSequence, .tap): true
        case (.physicalClick, .physicalClick): true
        case (.scale, .scale): true
        case (.rotation, .rotation): true
        case (.translation, .anyTranslation): true
        case let (.translation(direction, _, alignment, _), .horizontalTranslation):
            directionsOverlap(
                direction,
                minimumAlignment: alignment,
                .horizontal,
                minimumAlignment: builtInAxisAlignment
            )
        case let (.translation(direction, _, alignment, _), .verticalTranslation):
            directionsOverlap(
                direction,
                minimumAlignment: alignment,
                .vertical,
                minimumAlignment: builtInAxisAlignment
            )
        default: false
        }
    }

    private static func conflictPrecedes(_ lhs: GestureConflict, _ rhs: GestureConflict) -> Bool {
        if lhs.severity != rhs.severity { return lhs.severity > rhs.severity }
        if lhs.title != rhs.title { return lhs.title < rhs.title }
        return (lhs.otherGestureID?.uuidString ?? "") < (rhs.otherGestureID?.uuidString ?? "")
    }
}
