import Foundation
import KeyFlowCore

struct EarlyReservationOwner {
    let gestureID: UUID
    let fingerCount: Int
    let initialZone: GestureSurfaceZone
}

extension AppRuntimeController {
    func receiveCustomGesture(_ update: CustomGestureRuntimeUpdate) {
        guard !paused, gestureInputRouter.mode == .normal,
            update.snapshotGeneration == snapshot.compiledCustomGestures.snapshot.generation
        else { return }
        switch update.arbitration {
        case let .possible(summaries):
            updateEarlyReservation(for: update, possible: summaries)

        case let .committed(summary):
            if let activeCustomGestureID, activeCustomGestureID != summary.id {
                cancelActiveCustomGesture()
            }
            activeCustomGestureID = summary.id
            activeCustomGestureFingerCount = update.fingerCount
            keyboardEngine.setCustomGestureSuppression(fingerCount: update.fingerCount)
            guard
                let metadata = snapshot.compiledCustomGestures.metadataByGestureID[summary.id]
            else {
                cancelActiveCustomGesture()
                return
            }
            switch metadata.activation {
            case .continuousOneAxis, .continuousTwoAxis:
                guard dispatchedCustomGestureID != summary.id, let motion = update.motion else {
                    return
                }
                dispatchedCustomGestureID = summary.id
                let publishedMotion = customGestureMotionCoalescer.begin(motion)
                lastCustomGestureMotion = motion
                emitCustomGesture(
                    id: summary.id,
                    fingerCount: update.fingerCount,
                    phase: .began,
                    motion: publishedMotion
                )
            case .discrete, .staged:
                dispatchCustomGestureIfNeeded(id: summary.id, fingerCount: update.fingerCount)
            }

        case let .changed(summary):
            guard activeCustomGestureID == summary.id else {
                cancelActiveCustomGesture()
                return
            }
            guard isContinuousGesture(id: summary.id), let motion = update.motion else { return }
            lastCustomGestureMotion = motion
            guard let publishedMotion = customGestureMotionCoalescer.changed(motion) else { return }
            emitCustomGesture(
                id: summary.id,
                fingerCount: update.fingerCount,
                phase: .changed,
                motion: publishedMotion
            )

        case let .ended(summary):
            if let activeCustomGestureID, activeCustomGestureID != summary.id {
                cancelActiveCustomGesture()
            }
            if !isContinuousGesture(id: summary.id) {
                dispatchCustomGestureIfNeeded(id: summary.id, fingerCount: update.fingerCount)
            } else if dispatchedCustomGestureID == summary.id {
                let motion = update.motion ?? lastCustomGestureMotion
                let publishedMotion = motion.map { customGestureMotionCoalescer.finish($0) }
                emitCustomGesture(
                    id: summary.id,
                    fingerCount: update.fingerCount,
                    phase: .ended,
                    motion: publishedMotion
                )
            } else {
                finishUncommittedContinuousGesture(id: summary.id, update: update)
            }
            clearCustomGestureState()

        case .ambiguous, .cancelled, .noMatch:
            cancelActiveCustomGesture()
        }
    }

    func receiveKeyboardStatus(_ status: KeyboardEngineStatus) {
        keyboardEventTapHealthy = status == .running
        if !keyboardEventTapHealthy {
            clearEarlyReservation()
            cancelActiveCustomGesture()
        }
        onKeyboardStatus?(status)
    }

    func rebuildEarlyReservationOwners() {
        earlyReservationOwners.removeAll(keepingCapacity: true)
        for gesture in snapshot.compiledCustomGestures.snapshot.gestures {
            guard gesture.fingerCountRange.lowerBound == gesture.fingerCountRange.upperBound,
                let initialZone = gesture.initialZone,
                snapshot.compiledCustomGestures.metadataByGestureID[gesture.id]?.coexistence
                    == .earlyReservation
            else { continue }
            earlyReservationOwners.append(
                EarlyReservationOwner(
                    gestureID: gesture.id,
                    fingerCount: gesture.fingerCountRange.lowerBound,
                    initialZone: initialZone
                )
            )
        }
    }

    func cancelActiveCustomGesture() {
        if let id = activeCustomGestureID,
            let fingerCount = activeCustomGestureFingerCount,
            isContinuousGesture(id: id)
        {
            emitCustomGesture(
                id: id,
                fingerCount: fingerCount,
                phase: .cancelled,
                motion: lastCustomGestureMotion
            )
        }
        clearCustomGestureState()
    }

    /// A continuous gesture first seen as `.ended` (its commit was blocked
    /// until release) is never dispatched as a discrete action. A one-axis
    /// gesture replays its whole movement as began then ended; a two-axis
    /// gesture drives the window switcher, whose selection the user never
    /// saw, so it ends without an action.
    private func finishUncommittedContinuousGesture(
        id: UUID,
        update: CustomGestureRuntimeUpdate
    ) {
        guard
            snapshot.compiledCustomGestures.metadataByGestureID[id]?.activation
                == .continuousOneAxis,
            let motion = update.motion
        else { return }
        customGestureMotionCoalescer.reset()
        let origin = CustomGestureRuntimeMotion(
            timestamp: motion.timestamp,
            elapsed: motion.elapsed,
            translation: .zero,
            delta: .zero,
            velocity: .zero
        )
        let began = customGestureMotionCoalescer.begin(origin)
        emitCustomGesture(id: id, fingerCount: update.fingerCount, phase: .began, motion: began)
        let ended = customGestureMotionCoalescer.finish(motion)
        emitCustomGesture(id: id, fingerCount: update.fingerCount, phase: .ended, motion: ended)
    }

    private func clearCustomGestureState() {
        activeCustomGestureID = nil
        dispatchedCustomGestureID = nil
        activeCustomGestureFingerCount = nil
        lastCustomGestureMotion = nil
        customGestureMotionCoalescer.reset()
        earlyReservationGestureID = nil
        keyboardEngine.setCustomGestureSuppression(fingerCount: nil)
    }

    private func dispatchCustomGestureIfNeeded(id: UUID, fingerCount: Int) {
        guard dispatchedCustomGestureID != id,
            snapshot.compiledCustomGestures.metadataByGestureID[id] != nil,
            snapshot.compiledCustomGestures.snapshot.gestures.contains(where: { $0.id == id })
        else { return }
        dispatchedCustomGestureID = id
        emitCustomGesture(
            id: id,
            fingerCount: fingerCount,
            phase: .discrete,
            motion: nil
        )
    }

    private func emitCustomGesture(
        id: UUID,
        fingerCount: Int,
        phase: CustomGestureExecutionPhase,
        motion: CustomGestureRuntimeMotion?
    ) {
        guard let metadata = snapshot.compiledCustomGestures.metadataByGestureID[id],
            let gesture = snapshot.compiledCustomGestures.snapshot.gestures.first(where: {
                $0.id == id
            })
        else { return }
        onCustomGesture?(
            CustomGestureExecutionRequest(
                gestureID: id,
                definitionRevision: metadata.definitionRevision,
                displayName: gesture.displayName,
                fingerCount: fingerCount,
                action: metadata.action,
                activation: metadata.activation,
                phase: phase,
                motion: motion,
                translationDirection: metadata.translationDirection
            )
        )
    }

    private func isContinuousGesture(id: UUID) -> Bool {
        guard let activation = snapshot.compiledCustomGestures.metadataByGestureID[id]?.activation
        else { return false }
        return activation == .continuousOneAxis || activation == .continuousTwoAxis
    }

    private func updateEarlyReservation(
        for update: CustomGestureRuntimeUpdate,
        possible summaries: [GestureCandidateSummary]
    ) {
        guard keyboardEventTapHealthy, !earlyReservationOwners.isEmpty else {
            clearEarlyReservation()
            return
        }
        var ownerID: UUID?
        for owner in earlyReservationOwners
        where owner.fingerCount == update.fingerCount
            && owner.initialZone == update.initialZone
            && summaries.contains(where: { $0.id == owner.gestureID })
        {
            guard ownerID == nil else {
                clearEarlyReservation()
                return
            }
            ownerID = owner.gestureID
        }
        guard let ownerID else {
            clearEarlyReservation()
            return
        }
        guard earlyReservationGestureID != ownerID else { return }
        earlyReservationGestureID = ownerID
        keyboardEngine.setCustomGestureSuppression(fingerCount: update.fingerCount)
    }

    private func clearEarlyReservation() {
        guard earlyReservationGestureID != nil else { return }
        earlyReservationGestureID = nil
        keyboardEngine.setCustomGestureSuppression(fingerCount: nil)
    }
}
