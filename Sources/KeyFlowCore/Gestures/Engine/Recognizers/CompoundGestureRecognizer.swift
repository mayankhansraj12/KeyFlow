import Foundation

public struct CompoundGestureRecognizer: GesturePrimitiveRecognizing, Sendable {
    public let fingerCount: Int
    public let stages: [CompiledGestureStage]
    public private(set) var status: GesturePrimitiveStatus = .possible
    public private(set) var currentStageIndex = 0

    private var runner: GesturePrimitiveRunner
    /// The frame the current stage is measured from; a lead-in moves it on.
    private var stageBaseline: GestureFeatureVector?
    /// The frame the previous stage committed on; fixed for the stage.
    private var stageAnchor: GestureFeatureVector?
    private var stageStartElapsed: TimeInterval = 0
    /// Largest per-contact movement observed since `stageBaseline`.
    private var stageMovement = 0.0
    private var failure: GesturePrimitiveFailure?
    private let isConfigurationValid: Bool

    public init(fingerCount: Int, stages: [CompiledGestureStage]) {
        let safeStages = Array(stages.prefix(CompiledGesture.maximumStageCount))
        let fallback = CompiledGestureStage(
            primitive: .zone(start: nil, end: nil)
        )
        isConfigurationValid =
            !stages.isEmpty
            && stages.count <= CompiledGesture.maximumStageCount
        self.fingerCount = boundedFingerCount(fingerCount)
        self.stages = safeStages.isEmpty ? [fallback] : safeStages
        runner = GesturePrimitiveRunner(
            primitive: self.stages[0].primitive,
            fingerCount: self.fingerCount
        )
    }

    public mutating func update(
        _ features: GestureFeatureVector
    ) -> GesturePrimitiveEvaluation {
        if let retained = retainedTerminalEvaluation(failure: failure) { return retained }
        guard isConfigurationValid else { return fail(.stageCannotContinue(index: 0)) }
        absorbLeadIn(features)
        let rebased = GestureFeatureRebaser.rebase(
            features,
            from: stageBaseline,
            stageMovement: stageMovement
        )
        if stageBaseline != nil { stageMovement = rebased.maximumContactMovement }
        let evaluation = runner.update(rebased)
        switch evaluation.status {
        case .failed:
            return fail(evaluation.failure ?? .stageCannotContinue(index: currentStageIndex))
        case .cancelled:
            status = .cancelled
            return GesturePrimitiveEvaluation(status: .cancelled, progress: progress(evaluation.progress))
        case .possible:
            return GesturePrimitiveEvaluation(status: .possible, progress: progress(evaluation.progress))
        case .committed, .ended:
            guard currentStageIndex < stages.count - 1 else {
                status = evaluation.status
                return GesturePrimitiveEvaluation(status: evaluation.status, progress: 1)
            }
            guard evaluation.status == .committed, features.contactCount > 0 else {
                return fail(.stageCannotContinue(index: currentStageIndex))
            }
            currentStageIndex += 1
            stageAnchor = features
            stageStartElapsed = features.elapsed
            restartStage(at: features)
            return GesturePrimitiveEvaluation(
                status: .possible,
                progress: Double(currentStageIndex) / Double(stages.count)
            )
        }
    }

    public mutating func cancel() -> GesturePrimitiveEvaluation {
        guard !status.isTerminal else {
            return retainedTerminalEvaluation(failure: failure) ?? .possible
        }
        _ = runner.cancel()
        status = .cancelled
        return GesturePrimitiveEvaluation(status: .cancelled, progress: 0)
    }

    /// A stage starts when the hand starts it, not when the previous stage
    /// committed, so the lead-in never counts against the current stage's
    /// maximum duration or movement baseline:
    /// - After a directional stage, natural motion overshoots its activation
    ///   before it turns. While the motion since the baseline still continues
    ///   the previous stage and does not advance the current one, the current
    ///   stage restarts from this frame, and the turn point moves with it.
    /// - After any stage, the hand may rest before it moves on: after a hold,
    ///   physical click or zone from where that stage committed, after a
    ///   directional stage from the turn point. While every finger stays down
    ///   within sensor noise of that point, the current stage restarts from
    ///   this frame, so it is measured from where the hand leaves the rest.
    /// Either lead-in is bounded by the previous stage's maximum duration from
    /// its commit; a zone has none, so the current stage's bounds it instead.
    private mutating func absorbLeadIn(_ features: GestureFeatureVector) {
        guard currentStageIndex > 0, status == .possible, features.contactCount > 0,
            let baseline = stageBaseline, let anchor = stageAnchor
        else { return }
        let previous = stages[currentStageIndex - 1].primitive
        let current = stages[currentStageIndex].primitive
        guard let limit = previous.ownMaximumDuration ?? current.ownMaximumDuration,
            features.elapsed - stageStartElapsed <= limit
        else { return }
        if current.startsAfterRest,
            GestureFeatureRebaser.rebase(features, from: anchor).isAtRest(fingerCount: fingerCount)
        {
            restartStage(at: features)
            return
        }
        guard previous.overshootsIntoNextStage else { return }
        let motion = GestureFeatureRebaser.rebase(features, from: baseline)
        guard previous.isContinued(by: motion), !current.isContinued(by: motion) else { return }
        stageAnchor = features
        restartStage(at: features)
    }

    private mutating func restartStage(at features: GestureFeatureVector) {
        stageBaseline = features
        stageMovement = 0
        runner = GesturePrimitiveRunner(
            primitive: stages[currentStageIndex].primitive,
            fingerCount: fingerCount
        )
    }

    private func progress(_ stageProgress: Double) -> Double {
        (Double(currentStageIndex) + stageProgress) / Double(stages.count)
    }

    private mutating func fail(_ reason: GesturePrimitiveFailure) -> GesturePrimitiveEvaluation {
        status = .failed
        failure = reason
        return GesturePrimitiveEvaluation(status: .failed, progress: 0, failure: reason)
    }
}

enum GestureFeatureRebaser {
    /// Measures `features` relative to `baseline`, the frame a compound stage
    /// started on.
    /// - Parameter stageMovement: the largest per-contact movement already
    ///   observed since `baseline`; the result never reports less.
    static func rebase(
        _ features: GestureFeatureVector,
        from baseline: GestureFeatureVector?,
        stageMovement: Double = 0
    ) -> GestureFeatureVector {
        guard let baseline else { return features }
        let translation = NormalizedVector(
            x: features.translation.x - baseline.translation.x,
            y: features.translation.y - baseline.translation.y
        )
        let scale = baseline.scale > 0 ? features.scale / baseline.scale : 1
        let rotationDelta = features.rotationRadians - baseline.rotationRadians
        let displacements = stageDisplacements(features, since: baseline)
        // Vectors rebuilt from recordings carry no per-contact positions; the
        // growth of the session maximum is the closest estimate they allow.
        let movement =
            displacements.map { $0.reduce(0) { max($0, $1.offset.magnitude) } }
            ?? max(features.maximumContactMovement - baseline.maximumContactMovement, 0)
        var rebased = GestureFeatureVector(
            sequence: features.sequence,
            elapsed: max(features.elapsed - baseline.elapsed, 0),
            contactCount: features.contactCount,
            identityStayedStable: features.identityStayedStable,
            centroid: features.centroid,
            translation: translation,
            centroidDelta: features.centroidDelta,
            centroidVelocity: features.centroidVelocity,
            maximumContactMovement: max(stageMovement, movement),
            spread: features.spread,
            scale: scale,
            rotationRadians: atan2(sin(rotationDelta), cos(rotationDelta)),
            bounds: features.bounds,
            principalAxis: GesturePrincipalAxis(
                translation: GestureSurfaceAspect.physical(
                    translation,
                    ratio: features.surfaceAspectRatio
                )
            ),
            initialZone: baseline.currentZone,
            currentZone: features.currentZone,
            placementOrder: features.placementOrder,
            releaseOrder: features.releaseOrder,
            stationaryDuration: max(
                features.stationaryDuration - baseline.stationaryDuration,
                0
            ),
            physicalClickPhase: features.physicalClickPhase,
            surfaceAspectRatio: features.surfaceAspectRatio
        )
        rebased.contactDisplacements = displacements ?? []
        return rebased
    }

    /// Each contact's physical displacement since `baseline`, or nil when
    /// either vector has no per-contact positions.
    private static func stageDisplacements(
        _ features: GestureFeatureVector,
        since baseline: GestureFeatureVector
    ) -> [GestureContactDisplacement]? {
        guard !features.contactDisplacements.isEmpty, !baseline.contactDisplacements.isEmpty
        else { return nil }
        return features.contactDisplacements.compactMap { contact in
            guard
                let start = baseline.contactDisplacements.first(where: {
                    $0.identifier == contact.identifier
                })
            else { return nil }
            return GestureContactDisplacement(
                identifier: contact.identifier,
                offset: NormalizedVector(
                    x: contact.offset.x - start.offset.x,
                    y: contact.offset.y - start.offset.y
                )
            )
        }
    }
}

/// Stage-relative motion within these bounds is sensor noise, not a
/// deliberate movement.
private enum StageMotionNoise {
    static let translation = 0.002
    static let scaleDelta = 0.01
    static let rotationRadians = 0.01
}

extension GestureFeatureVector {
    /// Whether stage-relative motion stays within sensor noise with every
    /// finger still down.
    fileprivate func isAtRest(fingerCount: Int) -> Bool {
        contactCount == fingerCount
            && physicalTranslation.magnitude <= StageMotionNoise.translation
            && abs(scale - 1) <= StageMotionNoise.scaleDelta
            && abs(rotationRadians) <= StageMotionNoise.rotationRadians
    }
}

extension CompiledGesturePrimitive {
    /// The primitive's own time limit; a zone has none.
    fileprivate var ownMaximumDuration: TimeInterval? {
        switch self {
        case let .tap(duration, _), let .physicalClick(duration, _),
            let .hold(_, _, duration), let .translation(_, _, _, duration),
            let .scale(_, _, duration), let .rotation(_, _, duration),
            let .contactSequence(_, duration), let .shape(_, duration):
            duration
        case .zone:
            nil
        }
    }

    /// Whether a directional stage's motion naturally carries on past its
    /// activation. Any-direction movement has no direction to continue.
    fileprivate var overshootsIntoNextStage: Bool {
        switch self {
        case let .translation(direction, _, _, _): direction != .any
        case .scale, .rotation: true
        case .tap, .physicalClick, .hold, .zone, .contactSequence, .shape: false
        }
    }

    /// Whether a rest before this primitive starts is not part of it. A tap,
    /// click or hold measures the rest itself, and a zone commits at once.
    fileprivate var startsAfterRest: Bool {
        switch self {
        case .translation, .scale, .rotation, .shape, .contactSequence: true
        case .tap, .physicalClick, .hold, .zone: false
        }
    }

    /// Whether stage-relative `motion` moves further in this primitive's own
    /// direction, beyond sensor noise.
    fileprivate func isContinued(by motion: GestureFeatureVector) -> Bool {
        switch self {
        case let .translation(direction, _, alignment, _):
            let translation = motion.physicalTranslation
            return translation.magnitude > StageMotionNoise.translation
                && direction.alignment(with: translation) >= alignment
        case let .scale(direction, _, _):
            let delta = motion.scale - 1
            return (direction == .spread ? delta : -delta) > StageMotionNoise.scaleDelta
        case let .rotation(direction, _, _):
            let rotation = motion.rotationRadians
            return (direction == .counterclockwise ? rotation : -rotation)
                > StageMotionNoise.rotationRadians
        case .tap, .physicalClick, .hold, .zone, .contactSequence, .shape:
            return false
        }
    }
}
