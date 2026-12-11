import Foundation

@MainActor
protocol GestureInspectionSessionControlling: AnyObject {
    var sessionID: UUID { get }
    /// Physical clicks with exactly this finger count are consumed while the
    /// session is active. `nil`, the default, lets every native click through.
    func setPhysicalClickCapture(fingerCount: Int?)
    func finish()
}

@MainActor
final class GestureInspectionRoutingSession: GestureInspectionSessionControlling {
    let sessionID: UUID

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

    func setPhysicalClickCapture(fingerCount: Int?) {
        guard !isFinished else { return }
        runtime?.setGestureInspectionClickCapture(sessionID: sessionID, fingerCount: fingerCount)
    }

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        lease.finish()
        runtime?.finishGestureInspection(sessionID: sessionID)
    }

    deinit {
        lease.finish()
    }
}
