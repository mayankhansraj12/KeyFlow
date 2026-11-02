import Foundation
import KeyFlowCore

/// Replays one live Test Lab or sequence-qualification attempt through the
/// production arbiter without executing anything.
///
/// The runtime restarts its session whenever more fingers land, so this
/// evaluator rebuilds its arbiter the same way: frames from a staggered
/// landing are judged at their own contact count, and the attempt is judged
/// only once the candidate's full finger count is down.
struct GestureLiveAttemptEvaluator {
    let candidate: CompiledGesture

    private let snapshot: CompiledGestureSnapshot
    private var arbiter: GestureArbiter?
    private(set) var arbitratedFingerCount = 0
    private(set) var didMatch = false
    private(set) var wasAmbiguous = false
    private(set) var liveState = "Waiting"
    private(set) var liveProgress = 0.0
    private(set) var peakProgress = 0.0

    /// Returns nil when the candidate cannot be combined with the competing
    /// gestures into a valid snapshot.
    init?(candidate: CompiledGesture, competitors: [CompiledGesture], generation: UInt64) {
        guard
            let snapshot = try? CompiledGestureSnapshot(
                generation: generation,
                gestures: [candidate] + competitors.filter { $0.id != candidate.id }
            )
        else { return nil }
        self.candidate = candidate
        self.snapshot = snapshot
    }

    /// Whether arbitration ran at a finger count the candidate accepts. An
    /// attempt that never reached it proves nothing in either direction.
    var reachedCandidateFingerCount: Bool {
        candidate.fingerCountRange.contains(arbitratedFingerCount)
    }

    mutating func update(_ features: GestureFeatureVector) {
        let landedFingerCount = features.placementOrder.count
        if arbiter == nil || landedFingerCount > arbitratedFingerCount {
            arbiter = GestureArbiter(
                snapshot: snapshot,
                fingerCount: landedFingerCount,
                initialZone: features.initialZone
            )
            arbitratedFingerCount = landedFingerCount
            didMatch = false
            wasAmbiguous = false
            liveProgress = 0
            peakProgress = 0
        }
        guard var arbiter else { return }
        let update = arbiter.update(features)
        self.arbiter = arbiter
        consume(update)
    }

    private mutating func consume(_ update: GestureArbitrationUpdate) {
        switch update {
        case let .possible(summaries):
            let summary = summaries.first { $0.id == candidate.id }
            liveState = summary == nil ? "Competing" : "Possible"
            liveProgress = summary?.progress ?? 0
        case let .committed(summary), let .changed(summary), let .ended(summary):
            didMatch = didMatch || summary.id == candidate.id
            liveState = summary.id == candidate.id ? "Matched" : "Competing match"
            liveProgress = summary.id == candidate.id ? 1 : 0
        case .ambiguous:
            wasAmbiguous = true
            liveState = "Ambiguous"
            liveProgress = 1
        case .cancelled, .noMatch:
            liveState = "No match"
            liveProgress = 0
        }
        peakProgress = max(peakProgress, liveProgress)
    }
}
