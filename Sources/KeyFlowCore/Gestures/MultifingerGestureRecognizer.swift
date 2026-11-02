import Foundation

public struct TouchSample: Sendable {
    public let identifier: Int32
    public let x: Double
    public let y: Double

    public init(identifier: Int32, x: Double, y: Double) {
        self.identifier = identifier
        self.x = x
        self.y = y
    }
}

public enum GestureRecognitionEvent: Equatable, Sendable {
    case discrete(TriggerKind)
    case verticalChanged(fingerCount: Int, deltaY: Double)
    case verticalEnded
    case verticalCancelled
    case horizontalBegan(translationX: Double, translationY: Double)
    case horizontalChanged(translationX: Double, translationY: Double)
    case horizontalEnded(translationX: Double, translationY: Double)
    case horizontalCancelled
}

public struct MultifingerGestureRecognizer: Sendable {
    private struct Point: Sendable {
        let identifier: Int32
        let x: Double
        let y: Double
    }

    private struct Candidate: Sendable {
        enum Mode: Sendable {
            case undecided
            case vertical
            case horizontal
        }

        let startedAt: TimeInterval
        let initialPositions: [Point]
        let initialCentroid: Point
        var latestCentroid: Point
        var maximumFingerMovement: Double
        var lastInteractiveCentroid: Point
        var mode: Mode
    }

    private var candidate: Candidate?
    private var lockedUntilRelease = false
    private let thresholds: GestureRecognitionThresholds
    public private(set) var continuousConsumers: ContinuousGestureConsumers

    public init(
        thresholds: GestureRecognitionThresholds = .productionDefault,
        continuousConsumers: ContinuousGestureConsumers = .all
    ) {
        self.thresholds = thresholds
        self.continuousConsumers = continuousConsumers
    }

    /// Takes effect for axis commitment from the next frame; a lifecycle that already
    /// committed keeps its axis until release or cancellation.
    public mutating func setContinuousConsumers(_ consumers: ContinuousGestureConsumers) {
        continuousConsumers = consumers
    }

    public mutating func reset() {
        candidate = nil
        lockedUntilRelease = false
    }

    public mutating func cancel() -> GestureRecognitionEvent? {
        let result: GestureRecognitionEvent? =
            switch candidate?.mode {
            case .horizontal: .horizontalCancelled
            case .vertical: .verticalCancelled
            case .undecided, nil: nil
            }
        reset()
        return result
    }

    public mutating func suppressUntilRelease() -> GestureRecognitionEvent? {
        let result: GestureRecognitionEvent? =
            switch candidate?.mode {
            case .horizontal: .horizontalCancelled
            case .vertical: .verticalCancelled
            case .undecided, nil: nil
            }
        candidate = nil
        lockedUntilRelease = true
        return result
    }

    public mutating func process(
        points samples: [TouchSample],
        timestamp: TimeInterval,
        verticalResponseMilliseconds: Int = 0
    ) -> [GestureRecognitionEvent] {
        if samples.isEmpty {
            let result = candidate.map { finish($0, timestamp: timestamp) } ?? []
            reset()
            return result
        }

        guard !lockedUntilRelease else { return [] }
        guard samples.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            let result = cancellationEvents(for: candidate)
            candidate = nil
            lockedUntilRelease = true
            return result
        }
        guard samples.count <= 5 else {
            let result = cancellationEvents(for: candidate)
            candidate = nil
            lockedUntilRelease = true
            return result
        }

        if (3...5).contains(samples.count) {
            var sumX = 0.0
            var sumY = 0.0
            for (index, sample) in samples.enumerated() {
                guard
                    !samples[..<index].contains(where: {
                        $0.identifier == sample.identifier
                    })
                else {
                    let result = cancellationEvents(for: candidate)
                    candidate = nil
                    lockedUntilRelease = true
                    return result
                }
                sumX += sample.x
                sumY += sample.y
            }
            let center = Point(
                identifier: 0,
                x: sumX / Double(samples.count),
                y: sumY / Double(samples.count)
            )
            guard var current = candidate else {
                candidate = makeCandidate(samples: samples, center: center, timestamp: timestamp)
                return []
            }

            if samples.count > current.initialPositions.count,
                current.mode == .undecided,
                current.maximumFingerMovement < thresholds.contactUpgradeMaximumMovement
            {
                candidate = makeCandidate(samples: samples, center: center, timestamp: timestamp)
                return []
            }

            if samples.count < current.initialPositions.count {
                // Fingers commonly lift one at a time. Preserve the candidate
                // until the final contact releases so tap and horizontal end
                // semantics are based on the complete gesture.
                return []
            }

            guard
                samples.allSatisfy({ sample in
                    current.initialPositions.contains(where: {
                        $0.identifier == sample.identifier
                    })
                })
            else {
                let result = cancellationEvents(for: current)
                candidate = nil
                lockedUntilRelease = true
                return result
            }

            current.latestCentroid = center
            for sample in samples {
                guard
                    let initial = current.initialPositions.first(where: {
                        $0.identifier == sample.identifier
                    })
                else { continue }
                current.maximumFingerMovement = max(
                    current.maximumFingerMovement,
                    hypot(sample.x - initial.x, sample.y - initial.y)
                )
            }
            let overallX = current.latestCentroid.x - current.initialCentroid.x
            let overallY = current.latestCentroid.y - current.initialCentroid.y

            if current.mode == .horizontal {
                let movementSinceLastEvent = hypot(
                    current.latestCentroid.x - current.lastInteractiveCentroid.x,
                    current.latestCentroid.y - current.lastInteractiveCentroid.y
                )
                let changedEnough = movementSinceLastEvent >= thresholds.horizontalUpdateDistance
                if changedEnough {
                    current.lastInteractiveCentroid = current.latestCentroid
                }
                candidate = current
                return changedEnough
                    ? [.horizontalChanged(translationX: overallX, translationY: overallY)]
                    : []
            }

            if current.mode == .vertical {
                // Measure from the last emitted centroid so slow movement below the
                // noise floor per frame still accumulates into steps.
                let deltaY = current.latestCentroid.y - current.lastInteractiveCentroid.y
                guard abs(deltaY) >= thresholds.verticalDeltaNoiseFloor else {
                    candidate = current
                    return []
                }
                current.lastInteractiveCentroid = current.latestCentroid
                candidate = current
                return [.verticalChanged(fingerCount: current.initialPositions.count, deltaY: deltaY)]
            }

            let fingerCount = current.initialPositions.count
            if continuousConsumers.horizontalFingerCounts.contains(fingerCount),
                current.mode == .undecided,
                abs(overallX) >= thresholds.horizontalActivationDistance,
                abs(overallX) > abs(overallY) * thresholds.axisDominanceRatio
            {
                current.mode = .horizontal
                current.lastInteractiveCentroid = current.latestCentroid
                candidate = current
                return [.horizontalBegan(translationX: overallX, translationY: overallY)]
            }

            let responseDelay = Double(min(max(verticalResponseMilliseconds, 0), 500)) / 1_000
            if continuousConsumers.verticalFingerCounts.contains(fingerCount),
                abs(overallY) >= thresholds.verticalActivationDistance,
                abs(overallY) > abs(overallX) * thresholds.axisDominanceRatio,
                current.mode == .undecided,
                timestamp - current.startedAt >= responseDelay
            {
                current.mode = .vertical
                current.lastInteractiveCentroid = current.latestCentroid
                candidate = current
                return [
                    .verticalChanged(
                        fingerCount: current.initialPositions.count,
                        deltaY: overallY
                    )
                ]
            }
            candidate = current
            return []
        }

        // Do not commit when the first finger leaves the surface. Raw multitouch frames
        // frequently transition through one-to-three active contacts both because fingers
        // lift at slightly different times and because an individual contact can briefly
        // leave the touching state. The gesture ends only when every contact has lifted.
        return []
    }

    private func finish(_ candidate: Candidate, timestamp: TimeInterval) -> [GestureRecognitionEvent] {
        switch candidate.mode {
        case .horizontal:
            return [
                .horizontalEnded(
                    translationX: candidate.latestCentroid.x - candidate.initialCentroid.x,
                    translationY: candidate.latestCentroid.y - candidate.initialCentroid.y
                )
            ]
        case .vertical:
            return [.verticalEnded]
        case .undecided:
            break
        }
        let duration = timestamp - candidate.startedAt
        if duration <= thresholds.tapMaximumDuration,
            candidate.maximumFingerMovement <= thresholds.tapMaximumMovement,
            let trigger = tapTrigger(fingerCount: candidate.initialPositions.count)
        {
            return [.discrete(trigger)]
        }
        return []
    }

    private func makeCandidate(
        samples: [TouchSample],
        center: Point,
        timestamp: TimeInterval
    ) -> Candidate {
        var positions: [Point] = []
        positions.reserveCapacity(samples.count)
        for sample in samples {
            positions.append(
                Point(identifier: sample.identifier, x: sample.x, y: sample.y)
            )
        }
        return Candidate(
            startedAt: timestamp,
            initialPositions: positions,
            initialCentroid: center,
            latestCentroid: center,
            maximumFingerMovement: 0,
            lastInteractiveCentroid: center,
            mode: .undecided
        )
    }

    private func cancellationEvents(for candidate: Candidate?) -> [GestureRecognitionEvent] {
        switch candidate?.mode {
        case .horizontal: [.horizontalCancelled]
        case .vertical: [.verticalCancelled]
        case .undecided, nil: []
        }
    }

    private func tapTrigger(fingerCount: Int) -> TriggerKind? {
        switch fingerCount {
        case 3: .threeFingerTap
        case 4: .fourFingerTap
        case 5: .fiveFingerTap
        default: nil
        }
    }
}
