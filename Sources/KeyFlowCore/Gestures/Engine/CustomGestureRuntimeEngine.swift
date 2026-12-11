import Foundation

public struct CustomGestureRuntimeMotion: Equatable, Sendable {
    public let timestamp: TimeInterval
    public let elapsed: TimeInterval
    public let translation: NormalizedVector
    public let delta: NormalizedVector
    public let velocity: NormalizedVector

    public init(timestamp: TimeInterval, features: GestureFeatureVector) {
        self.timestamp = timestamp.isFinite ? timestamp : 0
        elapsed = max(features.elapsed, 0)
        translation = features.translation
        delta = features.centroidDelta
        velocity = features.centroidVelocity
    }

    public init(
        timestamp: TimeInterval,
        elapsed: TimeInterval,
        translation: NormalizedVector,
        delta: NormalizedVector,
        velocity: NormalizedVector
    ) {
        self.timestamp = timestamp.isFinite ? timestamp : 0
        self.elapsed = max(elapsed.isFinite ? elapsed : 0, 0)
        self.translation = translation
        self.delta = delta
        self.velocity = velocity
    }

    public func replacingDelta(_ delta: NormalizedVector) -> CustomGestureRuntimeMotion {
        CustomGestureRuntimeMotion(
            timestamp: timestamp,
            elapsed: elapsed,
            translation: translation,
            delta: delta,
            velocity: velocity
        )
    }
}

public struct CustomGestureRuntimeUpdate: Equatable, Sendable {
    public let snapshotGeneration: UInt64
    public let fingerCount: Int
    public let initialZone: GestureSurfaceZone
    public let arbitration: GestureArbitrationUpdate
    public let motion: CustomGestureRuntimeMotion?

    public init(
        snapshotGeneration: UInt64,
        fingerCount: Int,
        initialZone: GestureSurfaceZone,
        arbitration: GestureArbitrationUpdate,
        motion: CustomGestureRuntimeMotion? = nil
    ) {
        self.snapshotGeneration = snapshotGeneration
        self.fingerCount = boundedFingerCount(fingerCount)
        self.initialZone = initialZone
        self.arbitration = arbitration
        self.motion = motion
    }
}

/// Runs enabled custom gestures on the normal input route. The engine owns one
/// immutable compiled snapshot for a complete contact lifecycle and allocates
/// no feature state when that snapshot is empty.
public struct CustomGestureRuntimeEngine: Sendable {
    public private(set) var snapshot: CompiledGestureSnapshot

    private var featureSession: GestureSession?
    private var arbiter: GestureArbiter?
    private var sessionInitialZone: GestureSurfaceZone?
    private var lastFeatures: GestureFeatureVector?
    private var latestTimestamp: TimeInterval = 0
    private var sequence: UInt64 = 0
    private var sessionGeneration: UInt64 = 0
    private var isLockedUntilRelease = false
    private var sessionHasWinner = false

    public init(snapshot: CompiledGestureSnapshot = .empty) {
        self.snapshot = snapshot
    }

    public var isEnabled: Bool { !snapshot.gestures.isEmpty }

    /// Lets the outer input engine avoid even constructing `TouchSample`
    /// values for contact counts that cannot participate in custom recognition.
    public func requiresFrame(contactCount: Int) -> Bool {
        if contactCount == 0 { return featureSession != nil || isLockedUntilRelease }
        guard !isLockedUntilRelease else { return false }
        return featureSession != nil || snapshot.hasCandidates(fingerCount: contactCount)
    }

    public mutating func replaceSnapshot(
        _ snapshot: CompiledGestureSnapshot
    ) -> CustomGestureRuntimeUpdate? {
        let cancellation = cancel()
        self.snapshot = snapshot
        return cancellation
    }

    public mutating func reset() {
        featureSession = nil
        arbiter = nil
        sessionInitialZone = nil
        lastFeatures = nil
        latestTimestamp = 0
        isLockedUntilRelease = false
        sessionHasWinner = false
    }

    public mutating func cancel() -> CustomGestureRuntimeUpdate? {
        let fingerCount = featureSession?.fingerCount ?? GestureFrame.minimumContactCount
        let initialZone = sessionInitialZone ?? .center
        let update = arbiter?.cancel()
        reset()
        return update.map {
            CustomGestureRuntimeUpdate(
                snapshotGeneration: snapshot.generation,
                fingerCount: fingerCount,
                initialZone: initialZone,
                arbitration: $0
            )
        }
    }

    public mutating func suppressUntilRelease() -> CustomGestureRuntimeUpdate? {
        let update = cancel()
        isLockedUntilRelease = true
        return update
    }

    public mutating func process(
        points: [TouchSample],
        timestamp: TimeInterval
    ) -> CustomGestureRuntimeUpdate? {
        guard isEnabled else { return nil }
        latestTimestamp = timestamp
        sequence &+= 1
        guard sequence > 0 else { return failAndLock() }
        if points.isEmpty { return release(timestamp: timestamp) }
        guard !isLockedUntilRelease,
            points.count <= GestureFrame.maximumContactCount
        else {
            return failAndLock()
        }
        if let activeFingerCount = featureSession?.fingerCount {
            if points.count > activeFingerCount,
                !snapshot.hasCandidates(fingerCount: points.count)
            {
                // Once a relevant lifecycle has begun, an unsupported contact
                // upgrade must fail closed until full release. Otherwise a
                // remaining subset could accidentally start a second gesture.
                return failAndLock()
            }
        } else {
            // Most raw touch traffic is unrelated to configured custom
            // gestures. Avoid frame construction and feature allocation unless
            // this exact contact count has at least one candidate.
            guard snapshot.hasCandidates(fingerCount: points.count) else { return nil }
        }
        guard let frame = makeFrame(points: points, timestamp: timestamp) else {
            return failAndLock()
        }

        if let activeFingerCount = featureSession?.fingerCount, points.count > activeFingerCount {
            // A lifecycle that already produced a winner cannot start a second
            // gesture with more fingers; the winner is cancelled instead.
            guard !sessionHasWinner else { return failAndLock() }
            startSession(with: frame)
        } else if featureSession == nil {
            startSession(with: frame)
        }
        guard var session = featureSession else { return nil }
        let update = session.update(with: frame)
        featureSession = session
        return consume(update)
    }

    /// The finger count whose physical click-down a live candidate would
    /// accept right now, or nil when a native click must pass through. It is
    /// answered by replaying the click on a copy, so a candidate that already
    /// failed, timed out or lost to another winner never claims a click.
    public func physicalClickOwnerFingerCount() -> Int? {
        guard let fingerCount = lastFeatures?.contactCount,
            hasPhysicalClickCandidate(fingerCount: fingerCount)
        else { return nil }
        var probe = self
        guard
            let update = probe.processPhysicalClick(
                fingerCount: fingerCount,
                phase: .down,
                timestamp: latestTimestamp
            )
        else { return nil }
        switch update.arbitration {
        case .committed, .changed, .ended:
            return fingerCount
        case let .possible(summaries):
            return summaries.isEmpty ? nil : fingerCount
        case .cancelled, .ambiguous, .noMatch:
            return nil
        }
    }

    /// A click the system received ends custom recognition until release: no
    /// candidate may claim a click that also reached an application. A winner
    /// is cancelled; otherwise the lifecycle ends without a match.
    public mutating func rejectPhysicalClick() -> CustomGestureRuntimeUpdate? {
        guard let fingerCount = featureSession?.fingerCount else { return nil }
        let initialZone = sessionInitialZone ?? .center
        if let cancellation = failAndLock(), case .cancelled(.some) = cancellation.arbitration {
            return cancellation
        }
        return CustomGestureRuntimeUpdate(
            snapshotGeneration: snapshot.generation,
            fingerCount: fingerCount,
            initialZone: initialZone,
            arbitration: .noMatch
        )
    }

    public func hasPhysicalClickCandidate(fingerCount: Int) -> Bool {
        guard !isLockedUntilRelease,
            featureSession != nil,
            let initialZone = sessionInitialZone,
            GestureFrame.supportedContactCounts.contains(fingerCount)
        else { return false }
        return snapshot.candidates(
            fingerCount: fingerCount,
            initialZone: initialZone
        ).contains { gesture in
            gesture.stages.contains { stage in
                if case .physicalClick = stage.primitive { return true }
                return false
            }
        }
    }

    public mutating func processPhysicalClick(
        fingerCount: Int,
        phase: GesturePhysicalClickPhase,
        timestamp: TimeInterval
    ) -> CustomGestureRuntimeUpdate? {
        guard phase != .none,
            !isLockedUntilRelease,
            featureSession != nil,
            let lastFeatures,
            lastFeatures.contactCount == fingerCount
        else { return nil }
        sequence &+= 1
        guard sequence > 0 else { return failAndLock() }
        let elapsed = lastFeatures.elapsed + max(timestamp - latestTimestamp, 0)
        latestTimestamp = max(latestTimestamp, timestamp)
        let features = lastFeatures.withPhysicalClickPhase(
            phase,
            sequence: sequence,
            elapsed: elapsed
        )
        self.lastFeatures = features
        return arbitrate(features, fingerCount: fingerCount)
    }

    private mutating func release(
        timestamp: TimeInterval
    ) -> CustomGestureRuntimeUpdate? {
        defer {
            featureSession = nil
            arbiter = nil
            isLockedUntilRelease = false
            sessionHasWinner = false
        }
        guard var session = featureSession,
            let frame = makeFrame(points: [], timestamp: timestamp)
        else { return nil }
        let fingerCount = session.fingerCount
        let update = session.update(with: frame)
        featureSession = session
        return consume(update, fallbackFingerCount: fingerCount)
    }

    /// Physical width ÷ height of the trackpad the frames come from. Applied when
    /// the next contact lifecycle starts, so a change never reshapes a live gesture.
    public var surfaceAspectRatio = GestureSurfaceAspect.square

    private mutating func startSession(with frame: GestureFrame) {
        sessionGeneration &+= 1
        guard sessionGeneration > 0,
            let session = try? GestureSession(
                generation: sessionGeneration,
                initialFrame: frame,
                surfaceAspectRatio: surfaceAspectRatio
            )
        else {
            featureSession = nil
            arbiter = nil
            isLockedUntilRelease = true
            return
        }
        featureSession = session
        sessionInitialZone = Self.initialZone(for: frame)
        arbiter = nil
        sessionHasWinner = false
    }

    private mutating func consume(
        _ update: GestureSessionUpdate,
        fallbackFingerCount: Int? = nil
    ) -> CustomGestureRuntimeUpdate? {
        switch update {
        case let .possible(features), let .ended(features):
            lastFeatures = features
            return arbitrate(
                features,
                fingerCount: fallbackFingerCount ?? features.placementOrder.count
            )

        case .cancelled, .lockedUntilRelease:
            return failAndLock()
        }
    }

    private mutating func arbitrate(
        _ features: GestureFeatureVector,
        fingerCount: Int
    ) -> CustomGestureRuntimeUpdate? {
        if arbiter == nil {
            arbiter = GestureArbiter(
                snapshot: snapshot,
                fingerCount: fingerCount,
                initialZone: features.initialZone
            )
        }
        guard var arbiter else { return nil }
        let arbitration = arbiter.update(features)
        self.arbiter = arbiter
        if arbitration.hasWinner { sessionHasWinner = true }
        return CustomGestureRuntimeUpdate(
            snapshotGeneration: snapshot.generation,
            fingerCount: fingerCount,
            initialZone: features.initialZone,
            arbitration: arbitration,
            motion: CustomGestureRuntimeMotion(
                timestamp: latestTimestamp,
                features: features
            )
        )
    }

    private mutating func failAndLock() -> CustomGestureRuntimeUpdate? {
        let fingerCount = featureSession?.fingerCount ?? GestureFrame.minimumContactCount
        let initialZone = sessionInitialZone ?? .center
        let arbitration = arbiter?.cancel()
        featureSession = nil
        arbiter = nil
        lastFeatures = nil
        isLockedUntilRelease = true
        sessionHasWinner = false
        return arbitration.map {
            CustomGestureRuntimeUpdate(
                snapshotGeneration: snapshot.generation,
                fingerCount: fingerCount,
                initialZone: initialZone,
                arbitration: $0
            )
        }
    }

    private func makeFrame(
        points: [TouchSample],
        timestamp: TimeInterval
    ) -> GestureFrame? {
        try? GestureFrame(
            sequence: sequence,
            timestamp: timestamp,
            contacts: points.map {
                GestureFrameContact(
                    identifier: $0.identifier,
                    position: NormalizedPoint(x: $0.x, y: $0.y)
                )
            }
        )
    }

    private static func initialZone(for frame: GestureFrame) -> GestureSurfaceZone {
        guard !frame.contacts.isEmpty else { return .center }
        let count = Double(frame.contacts.count)
        let centroid = NormalizedPoint(
            x: frame.contacts.reduce(0) { $0 + $1.position.x } / count,
            y: frame.contacts.reduce(0) { $0 + $1.position.y } / count
        )
        return GestureSurfaceZone.containing(centroid)
    }
}

extension GestureArbitrationUpdate {
    /// A gesture won arbitration and owns the current contact lifecycle.
    public var hasWinner: Bool {
        switch self {
        case .committed, .changed, .ended: true
        case .possible, .cancelled, .ambiguous, .noMatch: false
        }
    }
}
