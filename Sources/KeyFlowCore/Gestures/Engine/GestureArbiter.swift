import Foundation

public enum GestureArbitrationUpdate: Equatable, Sendable {
    case possible([GestureCandidateSummary])
    case committed(GestureCandidateSummary)
    case changed(GestureCandidateSummary)
    case ended(GestureCandidateSummary)
    case cancelled(UUID?)
    case ambiguous([GestureCandidateSummary])
    case noMatch
}

public struct GestureArbiter: Sendable {
    public static let maximumPublishedCandidateCount = 8

    public let snapshotGeneration: UInt64

    private var candidates: [GestureCandidate]
    private let canOwnEarlyReservation: [Bool]
    private let reservationCandidateCount: Int
    private var winnerIndex: Int?
    private var ambiguousSummaries: [GestureCandidateSummary]?
    private var isTerminal = false

    public init(
        snapshot: CompiledGestureSnapshot,
        fingerCount: Int,
        initialZone: GestureSurfaceZone
    ) {
        snapshotGeneration = snapshot.generation
        candidates = snapshot.candidates(
            fingerCount: fingerCount,
            initialZone: initialZone
        ).map { GestureCandidate(gesture: $0, fingerCount: fingerCount) }
        canOwnEarlyReservation = candidates.map(\.gesture.canOwnEarlyReservation)
        reservationCandidateCount = canOwnEarlyReservation.count { $0 }
    }

    public mutating func update(
        _ features: GestureFeatureVector
    ) -> GestureArbitrationUpdate {
        guard !isTerminal else { return .noMatch }
        if let ambiguousSummaries {
            if features.contactCount == 0 { isTerminal = true }
            return .ambiguous(ambiguousSummaries)
        }
        if let winnerIndex {
            return updateWinner(at: winnerIndex, features: features)
        }

        for index in candidates.indices where candidates[index].isSurviving {
            _ = candidates[index].update(features)
        }
        if let topIndex = firstCommittedCandidateIndex() {
            let topSpecificity = candidates[topIndex].gesture.specificity
            let hasUnresolvedBlocker = candidates.indices.contains { index in
                index != topIndex
                    && candidates[index].isSurviving
                    && candidates[index].evaluation.status == .possible
                    && candidates[index].gesture.specificity >= topSpecificity
            }
            if hasUnresolvedBlocker {
                return .possible(possibleSummaries())
            }

            let equallyCommitted = equallyCommittedSummaries(specificity: topSpecificity)
            if equallyCommitted.count > 1 {
                let summaries = equallyCommitted
                ambiguousSummaries = summaries
                if features.contactCount == 0 { isTerminal = true }
                return .ambiguous(summaries)
            }

            winnerIndex = topIndex
            cancelCandidates(except: topIndex)
            let winner = candidates[topIndex].summary
            if winner.status == .ended {
                isTerminal = true
                return .ended(winner)
            }
            return .committed(winner)
        }

        let summaries = possibleSummaries()
        if features.contactCount == 0 || summaries.isEmpty {
            isTerminal = true
            return .noMatch
        }
        return .possible(summaries)
    }

    public mutating func cancel() -> GestureArbitrationUpdate {
        guard !isTerminal else { return .cancelled(winnerID) }
        cancelCandidates(except: nil)
        isTerminal = true
        return .cancelled(winnerID)
    }

    private var winnerID: UUID? {
        winnerIndex.map { candidates[$0].gesture.id }
    }

    private mutating func updateWinner(
        at index: Int,
        features: GestureFeatureVector
    ) -> GestureArbitrationUpdate {
        let evaluation = candidates[index].update(features)
        let summary = candidates[index].summary
        switch evaluation.status {
        case .possible:
            return .possible([summary])
        case .committed:
            return .changed(summary)
        case .ended:
            isTerminal = true
            return .ended(summary)
        case .failed, .cancelled:
            isTerminal = true
            return .cancelled(summary.id)
        }
    }

    private mutating func cancelCandidates(except winner: Int?) {
        for index in candidates.indices where index != winner && candidates[index].isSurviving {
            candidates[index].cancel()
        }
    }

    private func firstCommittedCandidateIndex() -> Int? {
        candidates.indices.first { index in
            guard candidates[index].isSurviving else { return false }
            let status = candidates[index].evaluation.status
            return status == .committed || status == .ended
        }
    }

    private func equallyCommittedSummaries(
        specificity: Int
    ) -> [GestureCandidateSummary] {
        var summaries: [GestureCandidateSummary] = []
        for candidate in candidates
        where candidate.isSurviving && candidate.gesture.specificity == specificity {
            let status = candidate.evaluation.status
            if status == .committed || status == .ended {
                summaries.append(candidate.summary)
            }
        }
        return summaries
    }

    /// Publishes at most `maximumPublishedCandidateCount` summaries in
    /// candidate order, except that every surviving candidate able to own an
    /// early keyboard reservation is always included: the app must see each of
    /// them to reserve only for a unique owner, wherever it ranks.
    private func possibleSummaries() -> [GestureCandidateSummary] {
        var pendingReservations = 0
        if reservationCandidateCount > 0 {
            for index in candidates.indices
            where canOwnEarlyReservation[index] && candidates[index].isSurviving {
                pendingReservations += 1
            }
        }
        var remainingCapacity = max(Self.maximumPublishedCandidateCount - pendingReservations, 0)
        var summaries: [GestureCandidateSummary] = []
        summaries.reserveCapacity(remainingCapacity + pendingReservations)
        for index in candidates.indices where candidates[index].isSurviving {
            if canOwnEarlyReservation[index] {
                summaries.append(candidates[index].summary)
                pendingReservations -= 1
            } else if remainingCapacity > 0 {
                summaries.append(candidates[index].summary)
                remainingCapacity -= 1
            }
            if remainingCapacity == 0 && pendingReservations == 0 { break }
        }
        return summaries
    }
}
