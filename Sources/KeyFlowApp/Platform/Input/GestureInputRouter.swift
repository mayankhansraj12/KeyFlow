import Foundation
import KeyFlowCore

enum GestureInputMode: Equatable, Sendable {
    case normal
    case inspecting(sessionID: UUID)
    case calibrating(
        sessionID: UUID,
        trialID: UUID,
        trialKind: GestureCalibrationTrialKind,
        expectedFingerCount: Int
    )
}

enum GestureInputRoutingError: Error, Equatable, Sendable {
    case sessionAlreadyActive
    case staleSession
}

enum GestureCalibrationClickPhase: Equatable, Sendable {
    case down
    case up
}

struct GestureCalibrationClickEvent: Equatable, Sendable {
    let sessionID: UUID
    let trialID: UUID
    let phase: GestureCalibrationClickPhase
    let fingerCount: Int
}

struct GestureCalibrationKeyboardPolicy: Equatable, Sendable {
    let sessionID: UUID
    let trialID: UUID
    let expectedFingerCount: Int
    let suppressesSystemGestures: Bool

    init(mode: GestureInputMode) {
        guard
            case let .calibrating(
                sessionID,
                trialID,
                trialKind,
                expectedFingerCount
            ) = mode
        else {
            preconditionFailure("A keyboard policy requires calibration mode")
        }
        self.sessionID = sessionID
        self.trialID = trialID
        self.expectedFingerCount = expectedFingerCount
        suppressesSystemGestures =
            switch trialKind {
            case .tap, .verticalSweep, .horizontalSweep, .diagonalRejection: true
            case .neutralContacts, .physicalClick, .stillnessRejection: false
            }
    }
}

final class GestureInputRouter: @unchecked Sendable {
    private struct ActiveRoute {
        let leaseID: UUID
        var mode: GestureInputMode
        var inspectionClickCaptureFingerCount: Int?
        let onFinish: @Sendable (UUID) -> Void
    }

    private let lock = NSLock()
    private var activeRoute: ActiveRoute?

    var mode: GestureInputMode {
        lock.withLock { activeRoute?.mode ?? .normal }
    }

    var calibrationKeyboardPolicy: GestureCalibrationKeyboardPolicy? {
        let snapshot = mode
        guard case .calibrating = snapshot else { return nil }
        return GestureCalibrationKeyboardPolicy(mode: snapshot)
    }

    /// The finger count whose physical clicks the active inspection consumes.
    /// It belongs to the route, so it is gone as soon as the route ends.
    var inspectionClickCaptureFingerCount: Int? {
        lock.withLock {
            guard case .inspecting = activeRoute?.mode else { return nil }
            return activeRoute?.inspectionClickCaptureFingerCount
        }
    }

    @discardableResult
    func setInspectionClickCapture(sessionID: UUID, fingerCount: Int?) -> Bool {
        let fingerCount = fingerCount.flatMap {
            GestureFrame.supportedContactCounts.contains($0) ? $0 : nil
        }
        return lock.withLock {
            guard var route = activeRoute,
                route.mode == .inspecting(sessionID: sessionID)
            else { return false }
            route.inspectionClickCaptureFingerCount = fingerCount
            activeRoute = route
            return true
        }
    }

    func acquireCalibration(
        sessionID: UUID,
        trial: GestureCalibrationTrial,
        onFinish: @escaping @Sendable (UUID) -> Void
    ) throws -> GestureInputRoutingLease {
        let leaseID = UUID()
        let mode = GestureInputMode.calibrating(
            sessionID: sessionID,
            trialID: trial.id,
            trialKind: trial.kind,
            expectedFingerCount: trial.expectedFingerCount
        )
        let acquired = lock.withLock { () -> Bool in
            guard activeRoute == nil else { return false }
            activeRoute = ActiveRoute(leaseID: leaseID, mode: mode, onFinish: onFinish)
            return true
        }
        guard acquired else { throw GestureInputRoutingError.sessionAlreadyActive }
        return GestureInputRoutingLease(
            leaseID: leaseID,
            sessionID: sessionID,
            router: self
        )
    }

    func acquireInspection(
        sessionID: UUID,
        onFinish: @escaping @Sendable (UUID) -> Void
    ) throws -> GestureInputRoutingLease {
        try acquire(
            sessionID: sessionID,
            mode: .inspecting(sessionID: sessionID),
            onFinish: onFinish
        )
    }

    fileprivate func update(
        leaseID: UUID,
        sessionID: UUID,
        trial: GestureCalibrationTrial
    ) -> Bool {
        lock.withLock {
            guard var route = activeRoute,
                route.leaseID == leaseID,
                route.mode.sessionID == sessionID
            else { return false }
            route.mode = .calibrating(
                sessionID: sessionID,
                trialID: trial.id,
                trialKind: trial.kind,
                expectedFingerCount: trial.expectedFingerCount
            )
            activeRoute = route
            return true
        }
    }

    @discardableResult
    fileprivate func release(leaseID: UUID, sessionID: UUID) -> Bool {
        let callback = lock.withLock { () -> (@Sendable (UUID) -> Void)? in
            guard let route = activeRoute,
                route.leaseID == leaseID,
                route.mode.sessionID == sessionID
            else { return nil }
            activeRoute = nil
            return route.onFinish
        }
        callback?(sessionID)
        return callback != nil
    }

    @discardableResult
    func cancelActiveRoute() -> Bool {
        let released = lock.withLock { () -> (UUID, @Sendable (UUID) -> Void)? in
            guard let route = activeRoute, let sessionID = route.mode.sessionID else { return nil }
            activeRoute = nil
            return (sessionID, route.onFinish)
        }
        if let released { released.1(released.0) }
        return released != nil
    }

    @discardableResult
    func cancelActiveCalibration() -> Bool {
        cancelActiveRoute()
    }

    private func acquire(
        sessionID: UUID,
        mode: GestureInputMode,
        onFinish: @escaping @Sendable (UUID) -> Void
    ) throws -> GestureInputRoutingLease {
        let leaseID = UUID()
        let acquired = lock.withLock { () -> Bool in
            guard activeRoute == nil else { return false }
            activeRoute = ActiveRoute(leaseID: leaseID, mode: mode, onFinish: onFinish)
            return true
        }
        guard acquired else { throw GestureInputRoutingError.sessionAlreadyActive }
        return GestureInputRoutingLease(
            leaseID: leaseID,
            sessionID: sessionID,
            router: self
        )
    }
}

final class GestureInputRoutingLease: @unchecked Sendable {
    let sessionID: UUID

    private let finishLock = NSLock()
    private let leaseID: UUID
    private weak var router: GestureInputRouter?
    private var isFinished = false

    fileprivate init(
        leaseID: UUID,
        sessionID: UUID,
        router: GestureInputRouter
    ) {
        self.leaseID = leaseID
        self.sessionID = sessionID
        self.router = router
    }

    @discardableResult
    func update(trial: GestureCalibrationTrial) -> Bool {
        guard !finishLock.withLock({ isFinished }) else { return false }
        return router?.update(
            leaseID: leaseID,
            sessionID: sessionID,
            trial: trial
        ) ?? false
    }

    func finish() {
        let shouldFinish = finishLock.withLock { () -> Bool in
            guard !isFinished else { return false }
            isFinished = true
            return true
        }
        if shouldFinish {
            router?.release(leaseID: leaseID, sessionID: sessionID)
        }
    }

    deinit {
        finish()
    }
}

private extension GestureInputMode {
    var sessionID: UUID? {
        switch self {
        case .normal: nil
        case let .inspecting(sessionID): sessionID
        case let .calibrating(sessionID, _, _, _): sessionID
        }
    }
}
