import Foundation
import KeyFlowCore

enum GestureLiveTouchPhase: Equatable, Sendable {
    case waiting
    case active
    case released
    case cancelled
    case stopped
}

enum GestureLiveTouchEngineState: String, Equatable, Sendable {
    case idle
    case possible
    case committed
    case ended
    case ambiguous
    case noMatch
    case cancelled
}

struct GestureLiveTouchContact: Equatable, Sendable {
    let ordinal: Int
    let position: NormalizedPoint
    let normalizedSize: Double
}

struct GestureLiveTouchSnapshot: Equatable, Sendable {
    let sessionID: UUID
    let sequence: UInt64
    let timestamp: TimeInterval
    let phase: GestureLiveTouchPhase
    let contacts: [GestureLiveTouchContact]
    let features: GestureFeatureVector?
    let engineState: GestureLiveTouchEngineState
    let candidates: [GestureCandidateSummary]

    var isTerminal: Bool {
        phase == .released || phase == .cancelled || phase == .stopped
    }
}

extension CustomGestureRuntimeUpdate {
    var liveTouchEngineState: GestureLiveTouchEngineState {
        switch arbitration {
        case .possible: .possible
        case .committed, .changed: .committed
        case .ended: .ended
        case .ambiguous: .ambiguous
        case .noMatch: .noMatch
        case .cancelled: .cancelled
        }
    }

    var liveTouchCandidates: [GestureCandidateSummary] {
        switch arbitration {
        case let .possible(summaries), let .ambiguous(summaries):
            summaries
        case let .committed(summary), let .changed(summary), let .ended(summary):
            [summary]
        case .cancelled, .noMatch:
            []
        }
    }
}

struct GestureLiveTouchPublicationGate {
    private let minimumInterval: TimeInterval
    private var lastPublicationTime: TimeInterval = -.infinity

    init(maximumFramesPerSecond: Int) {
        let boundedRate = min(max(maximumFramesPerSecond, 1), 60)
        minimumInterval = 1 / Double(boundedRate)
    }

    mutating func reset() {
        lastPublicationTime = -.infinity
    }

    mutating func shouldPublish(_ snapshot: GestureLiveTouchSnapshot) -> Bool {
        if snapshot.isTerminal || snapshot.timestamp < lastPublicationTime {
            lastPublicationTime = snapshot.timestamp
            return true
        }
        guard snapshot.timestamp - lastPublicationTime + 0.000_000_001 >= minimumInterval else {
            return false
        }
        lastPublicationTime = snapshot.timestamp
        return true
    }
}
