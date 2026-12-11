import Foundation

/// Derives candidate thresholds from accepted, labelled trials.
///
/// Every field keeps its production default unless the trials that inform it
/// were measured, and in sufficient number. Activation is placed just above the
/// largest along-axis travel of motions that must not commit (resting contacts,
/// taps, clicks), so calibration can make a gesture more responsive when the
/// trackpad is quiet and more deliberate only when resting motion demands it.
/// The thresholds initializer applies the final safety clamps.
enum GestureCalibrationThresholdDerivation {
    static let minimumNoiseSamples = 20
    /// A 10th percentile of fewer sweeps is effectively their minimum, so smaller
    /// plans keep the default activation and dominance.
    static let minimumSweepsPerAxis = 4
    static let minimumDiagonalControls = 2
    static let activationSafetyMargin = 1.5
    /// Activation must sit within the first quarter of the user's shortest
    /// typical sweep; otherwise resting and intentional motion overlap.
    static let intentFraction = 0.25
    static let dominanceMargin = 1.10
    static let tapDurationMargin: TimeInterval = 0.08
    static let negativeTapMovementFraction = 0.8

    /// Fields that fall back to production defaults together. Each axis falls
    /// back on its own so a faster horizontal commit survives a vertical regression.
    enum FieldGroup: CaseIterable {
        case verticalActivation
        case horizontalActivation
        case dominance
        /// Tap duration and movement.
        case tap
        /// Post-commit vertical noise floor and horizontal update distance.
        case stream
    }

    /// Candidates from most to least derived: each field group can fall back to
    /// production defaults independently, ending with the defaults themselves.
    static func candidates(
        from measurements: [GestureCalibrationMeasurement]
    ) -> [GestureRecognitionThresholds] {
        let derived = derive(from: measurements)
        let groups = FieldGroup.allCases
        var subsets: [Set<FieldGroup>] = []
        for size in stride(from: groups.count, through: 0, by: -1) {
            subsets += combinations(of: groups, size: size)
        }
        var result: [GestureRecognitionThresholds] = []
        for subset in subsets {
            let thresholds = derived.keeping(subset)
            if !result.contains(thresholds) { result.append(thresholds) }
        }
        return result
    }

    static func derive(from measurements: [GestureCalibrationMeasurement]) -> GestureRecognitionThresholds {
        let defaults = GestureRecognitionThresholds.productionDefault
        let evidence = Evidence(measurements)
        let noise = noise(from: evidence.noiseControls)
        let vertical = activation(.vertical, evidence: evidence, noise: noise)
        let horizontal = activation(.horizontal, evidence: evidence, noise: noise)
        let dominance = dominanceRatio(
            evidence: evidence,
            vertical: vertical ?? defaults.verticalActivationDistance,
            horizontal: horizontal ?? defaults.horizontalActivationDistance
        )
        let tap = tapLimits(evidence: evidence, noise: noise)

        return GestureRecognitionThresholds(
            contactUpgradeMaximumMovement: defaults.contactUpgradeMaximumMovement,
            horizontalActivationDistance: horizontal ?? defaults.horizontalActivationDistance,
            verticalActivationDistance: vertical ?? defaults.verticalActivationDistance,
            axisDominanceRatio: dominance ?? defaults.axisDominanceRatio,
            horizontalUpdateDistance: evidence.horizontalSweeps.isEmpty
                ? defaults.horizontalUpdateDistance
                : noise?.updateDistance ?? defaults.horizontalUpdateDistance,
            verticalDeltaNoiseFloor: evidence.verticalSweeps.isEmpty
                ? defaults.verticalDeltaNoiseFloor
                : noise?.floor ?? defaults.verticalDeltaNoiseFloor,
            tapMaximumDuration: tap?.duration ?? defaults.tapMaximumDuration,
            tapMaximumMovement: tap?.movement ?? defaults.tapMaximumMovement
        )
    }

    struct Noise: Equatable {
        /// Per-frame persisting-contact jitter ceiling with a safety margin.
        let floor: Double
        /// Smallest centroid change that represents movement rather than jitter.
        let updateDistance: Double
    }

    static func noise(from controls: [GestureCalibrationMeasurement]) -> Noise? {
        let samples = controls.flatMap(GestureCalibrationGeometry.persistingContactJitter)
        guard samples.count >= minimumNoiseSamples else { return nil }
        let axisSamples = samples.flatMap { [abs($0.x), abs($0.y)] }
        let p99 = RobustStatistics.percentile(axisSamples, probability: 0.99) ?? 0
        let mad = RobustStatistics.medianAbsoluteDeviation(axisSamples) ?? 0
        let magnitudeP99 = RobustStatistics.percentile(samples.map(\.magnitude), probability: 0.99) ?? 0
        return Noise(floor: max(p99 * 1.5, mad * 3), updateDistance: magnitudeP99 * 3)
    }

    private static func activation(
        _ axis: GestureCalibrationGeometry.Axis,
        evidence: Evidence,
        noise: Noise?
    ) -> Double? {
        let sweeps = evidence.sweeps(axis)
        guard sweeps.count >= minimumSweepsPerAxis, !evidence.restingControls.isEmpty else { return nil }
        let restingTravel =
            evidence.restingControls
            .map { GestureCalibrationGeometry.peakTravel($0).along(axis) }
            .max() ?? 0
        let safetyFloor = max((noise?.floor ?? 0) * 4, restingTravel * activationSafetyMargin)
        let reaches = sweeps.map { GestureCalibrationGeometry.peakTravel($0).along(axis) }
        guard let reach = RobustStatistics.percentile(reaches, probability: 0.10),
            safetyFloor <= reach * intentFraction
        else { return nil }
        return safetyFloor
    }

    private static func dominanceRatio(
        evidence: Evidence,
        vertical: Double,
        horizontal: Double
    ) -> Double? {
        let sweeps = evidence.verticalSweeps + evidence.horizontalSweeps
        guard evidence.diagonals.count >= minimumDiagonalControls,
            sweeps.count >= minimumSweepsPerAxis
        else { return nil }
        let diagonalCeiling = evidence.diagonals.compactMap {
            committingRatioCeiling($0, vertical: vertical, horizontal: horizontal)
        }.max()
        let sweepRatios = sweeps.compactMap { sweep -> Double? in
            guard let axis = GestureCalibrationGeometry.axis(for: sweep.trial.kind) else { return nil }
            return GestureCalibrationGeometry.dominanceRatio(
                sweep,
                whenTravelReaches: axis == .vertical ? vertical : horizontal,
                along: axis
            )
        }
        guard let diagonalCeiling,
            sweepRatios.count == sweeps.count,
            let sweepFloor = RobustStatistics.percentile(sweepRatios, probability: 0.10)
        else { return nil }
        let ratio = diagonalCeiling * dominanceMargin
        guard ratio * dominanceMargin <= sweepFloor else { return nil }
        return ratio
    }

    /// The largest axis ratio a diagonal control reached once its travel passed an
    /// activation distance, i.e. the ratio dominance must exceed to reject it.
    private static func committingRatioCeiling(
        _ measurement: GestureCalibrationMeasurement,
        vertical: Double,
        horizontal: Double
    ) -> Double? {
        var ceiling: Double?
        for element in GestureCalibrationGeometry.travelPath(measurement) {
            let x = abs(element.travel.x)
            let y = abs(element.travel.y)
            if y >= vertical { ceiling = max(ceiling ?? 0, y / max(x, 0.000_001)) }
            if x >= horizontal { ceiling = max(ceiling ?? 0, x / max(y, 0.000_001)) }
        }
        return ceiling
    }

    private static func tapLimits(
        evidence: Evidence,
        noise: Noise?
    ) -> (duration: TimeInterval, movement: Double)? {
        guard !evidence.taps.isEmpty else { return nil }
        let defaults = GestureRecognitionThresholds.productionDefault
        let movementNeed =
            (RobustStatistics.percentile(evidence.taps.map(maximumMovement), probability: 0.95) ?? 0)
            + max((noise?.floor ?? 0) * 2, 0.002)
        let durationNeed =
            (RobustStatistics.percentile(evidence.taps.compactMap(\.expectedContactDuration), probability: 0.95)
                ?? 0) + tapDurationMargin
        // Slow taps loosen the duration; nothing tightens it without evidence.
        let duration = max(defaults.tapMaximumDuration, durationNeed)
        // Movement tightens only below negative controls that the production
        // recognizer actually classified as taps, and never below real taps.
        let reactingMovement =
            evidence.negativeControls
            .filter { $0.observedEvents.contains(where: \.event.isDiscrete) }
            .map(maximumMovement)
            .min()
        let ceiling = reactingMovement.map { min(defaults.tapMaximumMovement, $0 * negativeTapMovementFraction) }
        return (duration, max(ceiling ?? defaults.tapMaximumMovement, movementNeed))
    }

    private static func maximumMovement(_ measurement: GestureCalibrationMeasurement) -> Double {
        measurement.expectedContactFrames.map(\.maximumContactDisplacement).max() ?? 0
    }

    private static func combinations(of groups: [FieldGroup], size: Int) -> [Set<FieldGroup>] {
        guard size > 0 else { return [[]] }
        guard groups.count >= size, let first = groups.first else { return [] }
        let rest = Array(groups.dropFirst())
        return combinations(of: rest, size: size - 1).map { $0.union([first]) }
            + combinations(of: rest, size: size)
    }
}

private struct Evidence {
    let verticalSweeps: [GestureCalibrationMeasurement]
    let horizontalSweeps: [GestureCalibrationMeasurement]
    let taps: [GestureCalibrationMeasurement]
    let diagonals: [GestureCalibrationMeasurement]
    let negativeControls: [GestureCalibrationMeasurement]
    /// Motions with recognizable contact counts that must never commit an axis.
    let restingControls: [GestureCalibrationMeasurement]
    let noiseControls: [GestureCalibrationMeasurement]

    init(_ measurements: [GestureCalibrationMeasurement]) {
        func trials(_ kinds: GestureCalibrationTrialKind...) -> [GestureCalibrationMeasurement] {
            measurements.filter { kinds.contains($0.trial.kind) }
        }
        let recognizable = GestureCalibrationMeasurement.recognizableContactCounts
        verticalSweeps = trials(.verticalSweep)
        horizontalSweeps = trials(.horizontalSweep)
        taps = trials(.tap)
        diagonals = trials(.diagonalRejection)
        negativeControls = trials(.diagonalRejection, .stillnessRejection)
        restingControls = trials(.neutralContacts, .stillnessRejection, .tap, .physicalClick).filter {
            recognizable.contains($0.trial.expectedFingerCount)
        }
        noiseControls = trials(.neutralContacts, .stillnessRejection).filter {
            recognizable.contains($0.trial.expectedFingerCount)
        }
    }

    func sweeps(_ axis: GestureCalibrationGeometry.Axis) -> [GestureCalibrationMeasurement] {
        switch axis {
        case .horizontal: horizontalSweeps
        case .vertical: verticalSweeps
        }
    }
}

extension GestureCalibrationMeasurement {
    /// Contact counts the fixed multifinger recognizer acts on.
    static let recognizableContactCounts = 3...5
}

private extension GestureRecognitionEvent {
    var isDiscrete: Bool {
        if case .discrete = self { return true }
        return false
    }
}

private extension GestureRecognitionThresholds {
    func keeping(_ groups: Set<GestureCalibrationThresholdDerivation.FieldGroup>) -> Self {
        let defaults = Self.productionDefault
        let tap = groups.contains(.tap)
        let stream = groups.contains(.stream)
        return Self(
            contactUpgradeMaximumMovement: defaults.contactUpgradeMaximumMovement,
            horizontalActivationDistance: groups.contains(.horizontalActivation)
                ? horizontalActivationDistance : defaults.horizontalActivationDistance,
            verticalActivationDistance: groups.contains(.verticalActivation)
                ? verticalActivationDistance : defaults.verticalActivationDistance,
            axisDominanceRatio: groups.contains(.dominance) ? axisDominanceRatio : defaults.axisDominanceRatio,
            horizontalUpdateDistance: stream ? horizontalUpdateDistance : defaults.horizontalUpdateDistance,
            verticalDeltaNoiseFloor: stream ? verticalDeltaNoiseFloor : defaults.verticalDeltaNoiseFloor,
            tapMaximumDuration: tap ? tapMaximumDuration : defaults.tapMaximumDuration,
            tapMaximumMovement: tap ? tapMaximumMovement : defaults.tapMaximumMovement
        )
    }
}
