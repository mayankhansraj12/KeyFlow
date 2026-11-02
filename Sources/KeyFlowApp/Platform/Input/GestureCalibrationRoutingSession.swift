import Foundation
import KeyFlowCore

@MainActor
protocol GestureCalibrationSessionControlling: AnyObject {
    var sessionID: UUID { get }
    /// Invoked at most once when the runtime ends the route without the owner
    /// asking (pause, sleep, provider stop). Never invoked after `finish()`.
    var onInterrupted: (@MainActor () -> Void)? { get set }
    func prepare(trial: GestureCalibrationTrial) throws
    func measurement(timedOut: Bool) throws -> GestureCalibrationMeasurement
    func finish()
}

@MainActor
final class GestureCalibrationRoutingSession: GestureCalibrationSessionControlling {
    let sessionID: UUID
    var onInterrupted: (@MainActor () -> Void)?

    private weak var runtime: AppRuntimeController?
    private let lease: GestureInputRoutingLease
    private var isFinished = false

    init(
        sessionID: UUID,
        runtime: AppRuntimeController,
        lease: GestureInputRoutingLease
    ) {
        self.sessionID = sessionID
        self.runtime = runtime
        self.lease = lease
    }

    func prepare(trial: GestureCalibrationTrial) throws {
        guard !isFinished, let runtime else { throw GestureInputRoutingError.staleSession }
        try runtime.prepareGestureCalibrationTrial(lease: lease, trial: trial)
    }

    func measurement(timedOut: Bool = false) throws -> GestureCalibrationMeasurement {
        guard !isFinished, let runtime else { throw GestureInputRoutingError.staleSession }
        return try runtime.gestureCalibrationMeasurement(
            sessionID: sessionID,
            timedOut: timedOut
        )
    }

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        lease.finish()
        runtime?.finishGestureCalibration(sessionID: sessionID)
    }

    /// The runtime ended the route (pause, stop, any external cancel). The
    /// owner hears about it at most once, and never after its own `finish()`.
    func routeEndedByRuntime() {
        guard !isFinished else { return }
        isFinished = true
        runtime?.finishGestureCalibration(sessionID: sessionID)
        let onInterrupted = onInterrupted
        self.onInterrupted = nil
        onInterrupted?()
    }

    deinit {
        lease.finish()
    }
}

/// Connects a calibration route's finish callback, registered before the
/// session exists, to that session without keeping it alive.
@MainActor
final class GestureCalibrationInterruptionRelay {
    weak var session: GestureCalibrationRoutingSession?

    func routeEnded() {
        session?.routeEndedByRuntime()
    }
}
