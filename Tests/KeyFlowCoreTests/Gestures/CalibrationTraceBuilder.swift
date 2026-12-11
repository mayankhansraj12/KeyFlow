import Foundation

@testable import KeyFlowCore

/// Builds calibration measurements the way the live capture records them:
/// contacts land one at a time, rest with small per-finger jitter, move, and
/// lift one at a time, while the production recognizer observes every frame.
enum CalibrationTraceBuilder {
    struct Motion {
        var dx: Double = 0
        var dy: Double = 0
        var duration: TimeInterval = 0
    }

    static let frameInterval: TimeInterval = 1.0 / 60.0

    static func measurement(
        kind: GestureCalibrationTrialKind,
        fingerCount: Int = 4,
        direction: GestureCalibrationDirection? = nil,
        rest: TimeInterval = 0.1,
        motion: Motion = .init(),
        drift: Motion = .init(),
        slidingFinger: (index: Int, dx: Double, dy: Double)? = nil,
        jitter: Double = 0.000_1,
        landingInterval: TimeInterval = 0.015,
        verticalResponseMilliseconds: Int = 0,
        leadingPointerRest: TimeInterval = 0,
        release: Bool = true,
        maximumDuration: TimeInterval = 8
    ) -> GestureCalibrationMeasurement {
        let samples = trace(
            fingerCount: fingerCount,
            rest: rest,
            motion: motion,
            drift: drift,
            slidingFinger: slidingFinger,
            jitter: jitter,
            landingInterval: landingInterval,
            leadingPointerRest: leadingPointerRest,
            release: release
        )
        guard
            let trial = try? GestureCalibrationTrial(
                kind: kind,
                expectedFingerCount: fingerCount,
                direction: direction,
                maximumDuration: maximumDuration,
                verticalResponseMilliseconds: verticalResponseMilliseconds
            )
        else { preconditionFailure("Trace trial must be valid") }
        return record(trial: trial, samples: samples)
    }

    /// Mirrors `GestureCalibrationCapture`: centroid, per-contact offsets keyed by
    /// landing slot, displacement from the first full contact set, and events.
    static func record(
        trial: GestureCalibrationTrial,
        samples: [(time: TimeInterval, contacts: [TouchSample])],
        thresholds: GestureRecognitionThresholds = .productionDefault
    ) -> GestureCalibrationMeasurement {
        var recognizer = MultifingerGestureRecognizer(thresholds: thresholds)
        var frames: [CalibrationFrameMetric] = []
        var events: [GestureCalibrationObservedEvent] = []
        var slots: [Int32: Int] = [:]
        var initial: [Int32: TouchSample]?
        var previous: (x: Double, y: Double)?
        let start = samples.first?.time ?? 0

        for sample in samples {
            let elapsed = sample.time - start
            let contacts = sample.contacts
            let centroid =
                contacts.isEmpty
                ? previous ?? (0, 0)
                : (
                    contacts.map(\.x).reduce(0, +) / Double(contacts.count),
                    contacts.map(\.y).reduce(0, +) / Double(contacts.count)
                )
            let prior = previous ?? centroid
            if initial == nil, contacts.count == trial.expectedFingerCount {
                initial = Dictionary(uniqueKeysWithValues: contacts.map { ($0.identifier, $0) })
            }
            let displacement = contacts.reduce(0.0) { result, contact in
                guard let origin = initial?[contact.identifier] else { return result }
                return max(result, hypot(contact.x - origin.x, contact.y - origin.y))
            }
            let offsets = contacts.map { contact -> CalibrationContactOffset in
                let slot = slots[contact.identifier] ?? slots.count
                slots[contact.identifier] = slot
                return CalibrationContactOffset(slot: slot, x: contact.x - centroid.0, y: contact.y - centroid.1)
            }
            frames.append(
                CalibrationFrameMetric(
                    elapsed: elapsed,
                    contactCount: contacts.count,
                    centroidX: centroid.0,
                    centroidY: centroid.1,
                    centroidDeltaX: centroid.0 - prior.0,
                    centroidDeltaY: centroid.1 - prior.1,
                    maximumContactDisplacement: displacement,
                    contactSpread: 0.06,
                    contacts: offsets
                )
            )
            previous = centroid
            let generated = recognizer.process(
                points: contacts,
                timestamp: elapsed,
                verticalResponseMilliseconds: trial.verticalResponseMilliseconds
            )
            events += generated.map { GestureCalibrationObservedEvent(elapsed: elapsed, event: $0) }
        }
        guard let measurement = try? GestureCalibrationMeasurement(trial: trial, frames: frames, observedEvents: events)
        else { preconditionFailure("Trace must stay within measurement bounds") }
        return measurement
    }

    static func trace(
        fingerCount: Int,
        rest: TimeInterval,
        motion: Motion,
        drift: Motion = .init(),
        slidingFinger: (index: Int, dx: Double, dy: Double)? = nil,
        jitter: Double,
        landingInterval: TimeInterval,
        leadingPointerRest: TimeInterval = 0,
        release: Bool = true
    ) -> [(time: TimeInterval, contacts: [TouchSample])] {
        var result: [(time: TimeInterval, contacts: [TouchSample])] = []
        var time = 0.0
        var frameIndex = 0
        let pointerFrames = Int((leadingPointerRest / frameInterval).rounded())
        for _ in 0..<pointerFrames {
            result.append((time, [contact(0, frame: frameIndex, jitter: jitter, offset: (0, 0))]))
            time += frameInterval
            frameIndex += 1
        }
        // A resting pointer finger is contact 0, so landing continues from it.
        for landed in 1...fingerCount {
            result.append((time, (0..<landed).map { contact($0, frame: frameIndex, jitter: jitter, offset: (0, 0)) }))
            time += landingInterval
            frameIndex += 1
        }
        let restFrames = Int((rest / frameInterval).rounded())
        let driftFrames = Int((drift.duration / frameInterval).rounded())
        let motionFrames = Int((motion.duration / frameInterval).rounded())
        let totalFrames = restFrames + driftFrames + motionFrames
        for step in 0..<totalFrames {
            let driftProgress = driftFrames == 0 ? 0 : min(Double(step - restFrames + 1), Double(driftFrames))
            let driftFraction = driftFrames == 0 ? 0 : max(driftProgress, 0) / Double(driftFrames)
            let motionStep = step - restFrames - driftFrames + 1
            let motionFraction = motionFrames == 0 ? 0 : min(max(Double(motionStep), 0) / Double(motionFrames), 1)
            let offset = (
                drift.dx * driftFraction + motion.dx * motionFraction,
                drift.dy * driftFraction + motion.dy * motionFraction
            )
            let contacts = (0..<fingerCount).map { index -> TouchSample in
                var position = offset
                if let slidingFinger, slidingFinger.index == index {
                    let fraction = Double(step + 1) / Double(max(totalFrames, 1))
                    position = (position.0 + slidingFinger.dx * fraction, position.1 + slidingFinger.dy * fraction)
                }
                return contact(index, frame: frameIndex, jitter: jitter, offset: position)
            }
            result.append((time, contacts))
            time += frameInterval
            frameIndex += 1
        }
        guard release, let last = result.last else { return result }
        for remaining in stride(from: fingerCount - 1, through: 1, by: -1) {
            time += 0.010
            result.append((time, Array(last.contacts.prefix(remaining))))
        }
        result.append((time + 0.010, []))
        return result
    }

    /// Deterministic per-finger jitter in [-amplitude, amplitude].
    private static func contact(
        _ index: Int,
        frame: Int,
        jitter: Double,
        offset: (Double, Double)
    ) -> TouchSample {
        func noise(_ salt: Double) -> Double {
            let value = sin(Double(frame) * 12.9898 + Double(index) * 78.233 + salt) * 43_758.5453
            return (value - value.rounded(.down)) * 2 - 1
        }
        return TouchSample(
            identifier: Int32(10 + index),
            x: 0.40 + Double(index) * 0.05 + offset.0 + noise(1.7) * jitter,
            y: 0.45 + (index == 0 ? -0.03 : 0) + offset.1 + noise(4.1) * jitter
        )
    }
}
