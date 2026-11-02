import Foundation
import KeyFlowCore

enum GestureCalibrationRecognitionPhase: Equatable, Sendable {
    case waiting
    case undecided
    case vertical
    case horizontal
    case tap
    case physicalClick
    case released
    case cancelled
}

struct GestureCalibrationLiveSnapshot: Equatable, Sendable {
    let sessionID: UUID
    let trialID: UUID
    let contactCount: Int
    /// Seconds since the attempt first reached the expected contact count.
    let elapsed: TimeInterval
    let maximumMovement: Double
    let recognitionPhase: GestureCalibrationRecognitionPhase
    /// Every contact lifted. Release snapshots are never throttled.
    let didRelease: Bool
    let didCompletePhysicalClick: Bool
    /// The recorded attempt reached the expected contact count at least once.
    var reachedExpectedContacts = false
    /// The bounded buffer filled; the trial must finish now.
    var didOverflow = false
    /// The largest contact count of an attempt that lifted before reaching the
    /// expected count and was discarded instead of being evaluated.
    var discardedContactCount: Int?
    /// Contacts were already down when the trial began; recording starts after a lift.
    var awaitingCleanStart = false
}

/// Records one calibration trial attempt from a clean start.
///
/// Recording starts only after a zero-contact frame, so a finger still down
/// from clicking a button is never captured. An attempt that lifts before
/// reaching the expected count is discarded, and the release frame and its
/// terminal events are always recorded, even after the buffer fills. A full
/// release ends the attempt: if the trial is not finished by then (a click or
/// stillness trial lifted early), the next landing discards it and starts a
/// fresh attempt, so one measurement never spans two touches.
@MainActor
final class GestureCalibrationCapture {
    let sessionID: UUID
    let trial: GestureCalibrationTrial

    private static let terminalEventReserve = 4

    private var recognizer: MultifingerGestureRecognizer
    private var frames: [CalibrationFrameMetric] = []
    private var events: [GestureCalibrationObservedEvent] = []
    private var initialPositions: [Int32: TouchSample]?
    private var slots: [Int32: Int] = [:]
    private var previousCentroid: (x: Double, y: Double)?
    private var startedAt: TimeInterval?
    private var expectedContactsAt: TimeInterval?
    private var identityStayedStable = true
    private var physicalMouseDownCount = 0
    private var physicalMouseUpCount = 0
    private var overflowed = false
    private var isArmed: Bool
    private var maximumContactCount = 0
    private var lastElapsed: TimeInterval = 0
    private var recognitionPhase: GestureCalibrationRecognitionPhase = .waiting
    private var maximumMovement = 0.0
    private var lastContactCount = 0
    private var isFinalized = false
    /// The attempt reached the expected count and then every contact lifted.
    private var attemptReleased = false

    init(
        sessionID: UUID,
        trial: GestureCalibrationTrial,
        thresholds: GestureRecognitionThresholds = .productionDefault,
        initialContactCount: Int = 0
    ) {
        self.sessionID = sessionID
        self.trial = trial
        recognizer = MultifingerGestureRecognizer(thresholds: thresholds)
        isArmed = initialContactCount <= 0
        lastContactCount = max(initialContactCount, 0)
        frames.reserveCapacity(min(GestureCalibrationMeasurement.maximumFrameCount, 128))
        events.reserveCapacity(16)
    }

    var didReachCapacity: Bool { overflowed }

    private var reachedExpectedContacts: Bool { expectedContactsAt != nil }

    func receive(samples: [TouchSample], timestamp: TimeInterval) -> GestureCalibrationLiveSnapshot {
        lastContactCount = samples.count
        let released = samples.isEmpty
        if isFinalized { return snapshot(didRelease: released) }
        guard isArmed else {
            isArmed = released
            return snapshot(didRelease: released)
        }
        if attemptReleased {
            // The release already ended this attempt; only a new landing
            // changes anything, and it starts over after that zero-contact frame.
            if released { return snapshot(didRelease: true) }
            resetAttempt(armed: true)
        }
        if released, !frames.isEmpty, !reachedExpectedContacts {
            let discarded = maximumContactCount
            resetAttempt(armed: true)
            return snapshot(didRelease: true, discardedContactCount: discarded)
        }
        if released, frames.isEmpty { return snapshot(didRelease: true) }
        guard released || canRecordFrame else {
            if !overflowed { markOverflow() }
            return snapshot()
        }

        record(samples: samples, timestamp: timestamp)
        let recognized = recognizer.process(
            points: samples,
            timestamp: timestamp,
            verticalResponseMilliseconds: trial.verticalResponseMilliseconds
        )
        append(recognized, elapsed: frames.last?.elapsed ?? 0, isTerminal: released)
        updateRecognitionPhase(events: recognized, released: released)
        attemptReleased = released
        return snapshot(didRelease: released)
    }

    func receivePhysicalClick(
        phase: GestureCalibrationClickPhase,
        fingerCount: Int
    ) -> GestureCalibrationLiveSnapshot {
        guard !isFinalized, isArmed else { return snapshot() }
        guard fingerCount == trial.expectedFingerCount else {
            identityStayedStable = false
            return snapshot()
        }
        switch phase {
        case .down:
            physicalMouseDownCount += 1
            recognitionPhase = .physicalClick
            if let event = recognizer.suppressUntilRelease() {
                append([event], elapsed: frames.last?.elapsed ?? 0, isTerminal: true)
            }
        case .up:
            physicalMouseUpCount += 1
        }
        // A click reported just after the release frame still belongs to the
        // released attempt, which can then finish.
        return snapshot(didRelease: attemptReleased, didCompletePhysicalClick: phase == .up)
    }

    func measurement(timedOut: Bool = false) throws -> GestureCalibrationMeasurement {
        let result = try GestureCalibrationMeasurement(
            trial: trial,
            frames: frames,
            observedEvents: events,
            identityStayedStable: identityStayedStable,
            physicalMouseDownCount: physicalMouseDownCount,
            physicalMouseUpCount: physicalMouseUpCount,
            timedOut: timedOut,
            overflowed: overflowed
        )
        isFinalized = true
        return result
    }

    func cancel() {
        resetAttempt(armed: false)
        recognitionPhase = .cancelled
    }

    /// The last frame slot is reserved so the release can always be recorded.
    private var canRecordFrame: Bool {
        !overflowed && frames.count < GestureCalibrationMeasurement.maximumFrameCount - 1
    }

    private func markOverflow() {
        guard reachedExpectedContacts else {
            // A long rest with too few contacts is not an attempt. Wait for a
            // clean lift instead of burning an attempt on an overflow.
            resetAttempt(armed: false)
            return
        }
        overflowed = true
    }

    private func record(samples: [TouchSample], timestamp: TimeInterval) {
        let start = startedAt ?? timestamp
        if startedAt == nil { startedAt = timestamp }
        let elapsed = max(timestamp - start, 0)
        let centroid = samples.isEmpty ? previousCentroid ?? (x: 0, y: 0) : Self.centroid(samples)
        let previous = previousCentroid ?? centroid
        var positions: [Int32: TouchSample] = [:]
        positions.reserveCapacity(samples.count)
        for sample in samples {
            if positions.updateValue(sample, forKey: sample.identifier) != nil {
                identityStayedStable = false
            }
        }
        updateIdentity(with: positions)
        let maximumDisplacement = Self.maximumDisplacement(
            positions: positions,
            initialPositions: initialPositions
        )
        maximumMovement = max(maximumMovement, maximumDisplacement)
        maximumContactCount = max(maximumContactCount, samples.count)
        if expectedContactsAt == nil, samples.count >= trial.expectedFingerCount {
            expectedContactsAt = elapsed
        }
        lastElapsed = expectedContactsAt.map { max(elapsed - $0, 0) } ?? 0
        if !samples.isEmpty, recognitionPhase == .waiting {
            recognitionPhase = .undecided
        }
        frames.append(
            CalibrationFrameMetric(
                elapsed: elapsed,
                contactCount: samples.count,
                centroidX: centroid.x,
                centroidY: centroid.y,
                centroidDeltaX: centroid.x - previous.x,
                centroidDeltaY: centroid.y - previous.y,
                maximumContactDisplacement: maximumDisplacement,
                contactSpread: Self.contactSpread(samples, centroid: centroid),
                contacts: contactOffsets(samples, centroid: centroid)
            )
        )
        previousCentroid = centroid
    }

    /// Stores derived offsets keyed by landing order, never hardware identifiers.
    private func contactOffsets(
        _ samples: [TouchSample],
        centroid: (x: Double, y: Double)
    ) -> [CalibrationContactOffset] {
        guard samples.count <= CalibrationContactOffset.maximumCount else { return [] }
        return samples.map { sample in
            let slot: Int
            if let existing = slots[sample.identifier] {
                slot = existing
            } else {
                slot = slots.count
                slots[sample.identifier] = slot
            }
            return CalibrationContactOffset(slot: slot, x: sample.x - centroid.x, y: sample.y - centroid.y)
        }
    }

    private func resetAttempt(armed: Bool) {
        recognizer.reset()
        frames.removeAll(keepingCapacity: true)
        events.removeAll(keepingCapacity: true)
        initialPositions = nil
        slots.removeAll(keepingCapacity: true)
        previousCentroid = nil
        startedAt = nil
        expectedContactsAt = nil
        identityStayedStable = true
        physicalMouseDownCount = 0
        physicalMouseUpCount = 0
        maximumContactCount = 0
        maximumMovement = 0
        lastElapsed = 0
        recognitionPhase = .waiting
        isArmed = armed
        attemptReleased = false
    }

    private func updateRecognitionPhase(
        events: [GestureRecognitionEvent],
        released: Bool
    ) {
        for event in events {
            switch event {
            case .discrete: recognitionPhase = .tap
            case .verticalChanged: recognitionPhase = .vertical
            case .horizontalBegan, .horizontalChanged: recognitionPhase = .horizontal
            case .verticalEnded, .horizontalEnded: recognitionPhase = .released
            case .verticalCancelled, .horizontalCancelled: recognitionPhase = .cancelled
            }
        }
        if released, events.isEmpty { recognitionPhase = .released }
    }

    private func snapshot(
        didRelease: Bool = false,
        didCompletePhysicalClick: Bool = false,
        discardedContactCount: Int? = nil
    ) -> GestureCalibrationLiveSnapshot {
        GestureCalibrationLiveSnapshot(
            sessionID: sessionID,
            trialID: trial.id,
            contactCount: lastContactCount,
            elapsed: lastElapsed,
            maximumMovement: maximumMovement,
            recognitionPhase: recognitionPhase,
            didRelease: didRelease,
            didCompletePhysicalClick: didCompletePhysicalClick,
            reachedExpectedContacts: reachedExpectedContacts,
            didOverflow: overflowed,
            discardedContactCount: discardedContactCount,
            awaitingCleanStart: !isArmed && !isFinalized
        )
    }

    private func updateIdentity(with positions: [Int32: TouchSample]) {
        guard positions.count == trial.expectedFingerCount else { return }
        guard let initialPositions else {
            self.initialPositions = positions
            return
        }
        if positions.keys.count != initialPositions.keys.count
            || !positions.keys.allSatisfy({ initialPositions[$0] != nil })
        {
            identityStayedStable = false
        }
    }

    /// Non-terminal events stop short of the cap so release events always fit.
    private func append(_ newEvents: [GestureRecognitionEvent], elapsed: TimeInterval, isTerminal: Bool) {
        let limit =
            GestureCalibrationMeasurement.maximumEventCount - (isTerminal ? 0 : Self.terminalEventReserve)
        for event in newEvents {
            guard events.count < limit else {
                if !isTerminal { markOverflow() }
                return
            }
            events.append(.init(elapsed: elapsed, event: event))
        }
    }

    private static func centroid(_ samples: [TouchSample]) -> (x: Double, y: Double) {
        guard !samples.isEmpty else { return (0, 0) }
        let sum = samples.reduce((x: 0.0, y: 0.0)) {
            ($0.x + $1.x, $0.y + $1.y)
        }
        return (sum.x / Double(samples.count), sum.y / Double(samples.count))
    }

    private static func maximumDisplacement(
        positions: [Int32: TouchSample],
        initialPositions: [Int32: TouchSample]?
    ) -> Double {
        guard let initialPositions else { return 0 }
        return positions.reduce(0) { result, element in
            guard let initial = initialPositions[element.key] else { return result }
            return max(result, hypot(element.value.x - initial.x, element.value.y - initial.y))
        }
    }

    private static func contactSpread(
        _ samples: [TouchSample],
        centroid: (x: Double, y: Double)
    ) -> Double {
        guard !samples.isEmpty else { return 0 }
        let total = samples.reduce(0.0) {
            $0 + hypot($1.x - centroid.x, $1.y - centroid.y)
        }
        return total / Double(samples.count)
    }
}
