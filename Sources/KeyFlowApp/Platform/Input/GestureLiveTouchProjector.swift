import Foundation
import KeyFlowCore

struct GestureLiveTouchProjector {
    let sessionID: UUID
    private let surfaceAspectRatio: Double

    private var sequence: UInt64 = 0
    private var generation: UInt64 = 0
    private var featureSession: GestureSession?
    private var contactOrdinals: [Int32: Int] = [:]
    private var lastVisibleContacts: [GestureLiveTouchContact] = []
    private var lastFeatures: GestureFeatureVector?
    private var latestTimestamp: TimeInterval = 0
    private var nextOrdinal = 1
    private var isLockedUntilRelease = false

    init(sessionID: UUID, surfaceAspectRatio: Double = GestureSurfaceAspect.square) {
        self.sessionID = sessionID
        self.surfaceAspectRatio = surfaceAspectRatio
    }

    mutating func project(
        _ frame: RawTouchFrame,
        recognition: CustomGestureRuntimeUpdate? = nil
    ) -> GestureLiveTouchSnapshot {
        sequence &+= 1
        latestTimestamp = frame.timestamp
        guard sequence > 0 else {
            return cancelledSnapshot(timestamp: frame.timestamp)
        }
        if frame.points.isEmpty {
            return release(timestamp: frame.timestamp, recognition: recognition)
        }
        guard !isLockedUntilRelease,
            GestureFrame.supportedContactCounts.contains(frame.points.count),
            frame.points.allSatisfy({ point in
                point.x.isFinite && point.y.isFinite
                    && (0...1).contains(point.x) && (0...1).contains(point.y)
            })
        else {
            isLockedUntilRelease = true
            featureSession = nil
            return cancelledSnapshot(timestamp: frame.timestamp)
        }

        let identifiers = Set(frame.points.map(\.identifier))
        guard identifiers.count == frame.points.count else {
            isLockedUntilRelease = true
            featureSession = nil
            return cancelledSnapshot(timestamp: frame.timestamp)
        }
        assignOrdinals(to: identifiers)

        let gestureFrame: GestureFrame
        do {
            gestureFrame = try GestureFrame(
                sequence: sequence,
                timestamp: frame.timestamp,
                contacts: frame.points.map {
                    GestureFrameContact(
                        identifier: $0.identifier,
                        position: NormalizedPoint(x: Double($0.x), y: Double($0.y))
                    )
                }
            )
        } catch {
            isLockedUntilRelease = true
            featureSession = nil
            return cancelledSnapshot(timestamp: frame.timestamp)
        }

        if shouldRestartFeatureSession(for: gestureFrame) {
            generation &+= 1
            // Frames name the trackpad they came from, so switching trackpads
            // mid-session draws the next lifecycle in that device's proportions.
            featureSession = try? GestureSession(
                generation: generation,
                initialFrame: gestureFrame,
                surfaceAspectRatio: frame.surfaceAspectRatio ?? surfaceAspectRatio
            )
        }
        let features = updateFeatures(with: gestureFrame)
        let contacts = visibleContacts(from: frame.points)
        lastFeatures = features
        lastVisibleContacts = contacts
        return GestureLiveTouchSnapshot(
            sessionID: sessionID,
            sequence: sequence,
            timestamp: frame.timestamp,
            phase: .active,
            contacts: contacts,
            features: features,
            engineState: recognition?.liveTouchEngineState ?? .idle,
            candidates: recognition?.liveTouchCandidates ?? []
        )
    }

    mutating func projectPhysicalClick(
        phase: GesturePhysicalClickPhase,
        recognition: CustomGestureRuntimeUpdate?,
        timestamp: TimeInterval
    ) -> GestureLiveTouchSnapshot? {
        guard phase != .none, !lastVisibleContacts.isEmpty, let lastFeatures else { return nil }
        sequence &+= 1
        guard sequence > 0 else { return cancelledSnapshot(timestamp: timestamp) }
        let elapsed = lastFeatures.elapsed + max(timestamp - latestTimestamp, 0)
        latestTimestamp = max(latestTimestamp, timestamp)
        let features = lastFeatures.withPhysicalClickPhase(
            phase,
            sequence: sequence,
            elapsed: elapsed
        )
        self.lastFeatures = features
        return GestureLiveTouchSnapshot(
            sessionID: sessionID,
            sequence: sequence,
            timestamp: timestamp,
            phase: .active,
            contacts: lastVisibleContacts,
            features: features,
            engineState: recognition?.liveTouchEngineState ?? .possible,
            candidates: recognition?.liveTouchCandidates ?? []
        )
    }

    mutating func stop(timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime)
        -> GestureLiveTouchSnapshot
    {
        isLockedUntilRelease = true
        featureSession = nil
        lastFeatures = nil
        lastVisibleContacts.removeAll(keepingCapacity: true)
        return GestureLiveTouchSnapshot(
            sessionID: sessionID,
            sequence: sequence,
            timestamp: timestamp,
            phase: .stopped,
            contacts: [],
            features: nil,
            engineState: .cancelled,
            candidates: []
        )
    }

    private mutating func release(
        timestamp: TimeInterval,
        recognition: CustomGestureRuntimeUpdate?
    ) -> GestureLiveTouchSnapshot {
        let features: GestureFeatureVector?
        if var session = featureSession,
            let releaseFrame = try? GestureFrame(
                sequence: sequence,
                timestamp: timestamp,
                contacts: []
            )
        {
            if case let .ended(vector) = session.update(with: releaseFrame) {
                features = vector
            } else {
                features = nil
            }
        } else {
            features = nil
        }
        featureSession = nil
        lastFeatures = nil
        lastVisibleContacts.removeAll(keepingCapacity: true)
        contactOrdinals.removeAll(keepingCapacity: true)
        nextOrdinal = 1
        isLockedUntilRelease = false
        return GestureLiveTouchSnapshot(
            sessionID: sessionID,
            sequence: sequence,
            timestamp: timestamp,
            phase: .released,
            contacts: [],
            features: features,
            engineState: recognition?.liveTouchEngineState ?? .ended,
            candidates: recognition?.liveTouchCandidates ?? []
        )
    }

    private mutating func assignOrdinals(to identifiers: Set<Int32>) {
        for identifier in identifiers.sorted() where contactOrdinals[identifier] == nil {
            contactOrdinals[identifier] = nextOrdinal
            nextOrdinal += 1
        }
    }

    private func shouldRestartFeatureSession(for frame: GestureFrame) -> Bool {
        guard let featureSession else { return true }
        return frame.contacts.count > featureSession.fingerCount
    }

    private mutating func updateFeatures(with frame: GestureFrame) -> GestureFeatureVector? {
        guard var session = featureSession else { return nil }
        let update = session.update(with: frame)
        featureSession = session
        switch update {
        case let .possible(vector): return vector
        case let .ended(vector): return vector
        case .cancelled, .lockedUntilRelease:
            featureSession = nil
            return nil
        }
    }

    private func visibleContacts(from points: [RawTouchPoint]) -> [GestureLiveTouchContact] {
        points.compactMap { point in
            guard let ordinal = contactOrdinals[point.identifier] else { return nil }
            return GestureLiveTouchContact(
                ordinal: ordinal,
                position: NormalizedPoint(x: Double(point.x), y: Double(point.y)),
                normalizedSize: min(max(Double(point.size), 0), 1)
            )
        }
        .sorted { $0.ordinal < $1.ordinal }
    }

    private func cancelledSnapshot(timestamp: TimeInterval) -> GestureLiveTouchSnapshot {
        GestureLiveTouchSnapshot(
            sessionID: sessionID,
            sequence: sequence,
            timestamp: timestamp,
            phase: .cancelled,
            contacts: [],
            features: nil,
            engineState: .cancelled,
            candidates: []
        )
    }
}
