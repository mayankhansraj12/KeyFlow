import Foundation
import KeyFlowCore

/// A physical click phase forwarded to recognition after the event tap has
/// already decided whether the native click is consumed.
struct GesturePhysicalClick: Equatable, Sendable {
    let fingerCount: Int
    let phase: GesturePhysicalClickPhase
    let consumesNativeClick: Bool
    /// The route the decision was made for; a click is dropped if the route
    /// changed before it was delivered.
    let route: GestureInputMode
    /// Touch-frame clock time, or nil when no frame has been observed yet.
    let timestamp: TimeInterval?
}

/// Answers on the event-tap thread, without waiting on the main actor or the
/// recognition queue, whether a physical click is consumed. Routing and
/// recognition publish their current state here; click phases are delivered
/// to them asynchronously afterwards.
///
/// Clicks are stamped in the touch-frame clock. MultitouchSupport frame
/// timestamps share no documented epoch with the event tap, so the gate keeps
/// the offset between each observed frame's timestamp and the host uptime at
/// which it arrived, and converts a click's host uptime with the newest offset.
///
/// A normal-route consumption is a prediction from the last processed frame. It
/// fails open (the click reaches the system) while frames are still queued for
/// recognition or the newest processed frame is older than
/// `maximumPredictionAge`, unless a custom gesture already won the lifecycle.
final class GesturePhysicalClickGate: @unchecked Sendable {
    /// The bridge forwards still frames for click-stage finger counts at up to
    /// 60 Hz, paced by device frames, so fresh recognition state is at most about
    /// two forwarded frame intervals old.
    static let maximumPredictionAge: TimeInterval = 0.05

    /// The finger count whose click-down a live custom click candidate would
    /// accept, and whether a custom gesture already won the lifecycle.
    struct NormalClickOwner: Equatable, Sendable {
        let fingerCount: Int
        let isCommitted: Bool
    }

    private let lock = NSLock()
    private let router: GestureInputRouter
    private var normalClickOwner: NormalClickOwner?
    private var queuedFrameCount = 0
    private var processedFrameTimestamp: TimeInterval?
    private var frameClockOffset: TimeInterval?

    init(router: GestureInputRouter) {
        self.router = router
    }

    /// Normal recognition publishes, after each frame or change it processed, the
    /// click owner and the timestamp of the newest processed frame.
    /// `processedQueuedFrames` counts queued frames this publication accounts for.
    func publishNormalRecognition(
        clickOwner: NormalClickOwner?,
        processedFrameTimestamp: TimeInterval?,
        processedQueuedFrames: Int = 0
    ) {
        lock.withLock {
            normalClickOwner = clickOwner
            self.processedFrameTimestamp = processedFrameTimestamp
            queuedFrameCount = max(queuedFrameCount - processedQueuedFrames, 0)
        }
    }

    /// Whether a click-down with this finger count is consumed. Inspection
    /// consumes only the finger count an armed recording captures; normal
    /// mode only a click a live custom click candidate will accept, judged
    /// from fresh recognition state, so fixed click mappings and native clicks
    /// keep working otherwise. `timestamp` is the click's touch-frame time; nil
    /// converts `hostTime`.
    func consumesClick(
        fingerCount: Int,
        route: GestureInputMode? = nil,
        timestamp: TimeInterval? = nil,
        hostTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        guard GestureFrame.supportedContactCounts.contains(fingerCount) else { return false }
        switch route ?? router.mode {
        case .normal:
            let decision = lock.withLock { () -> (consumes: Bool, isStale: Bool) in
                guard let owner = normalClickOwner, owner.fingerCount == fingerCount else {
                    return (false, false)
                }
                if owner.isCommitted { return (true, false) }
                let clickTime = timestamp ?? frameClockOffset.map { hostTime + $0 }
                guard queuedFrameCount == 0, let processedFrameTimestamp, let clickTime,
                    clickTime - processedFrameTimestamp <= Self.maximumPredictionAge + 0.000_001
                else { return (false, true) }
                return (true, false)
            }
            if decision.isStale { KeyFlowPerformance.event("ClickPredictionStale", using: KeyFlowPerformance.input) }
            return decision.consumes
        case .inspecting:
            return router.inspectionClickCaptureFingerCount == fingerCount
        case .calibrating:
            return false
        }
    }

    /// Calibration consumes only clicks of the active trial's expected count.
    func consumesCalibrationClick(_ event: GestureCalibrationClickEvent) -> Bool {
        guard
            case let .calibrating(sessionID, trialID, _, expectedFingerCount) = router.mode
        else { return false }
        return event.sessionID == sessionID
            && event.trialID == trialID
            && event.fingerCount == expectedFingerCount
    }

    func observeFrame(
        timestamp: TimeInterval,
        hostTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        guard timestamp.isFinite, hostTime.isFinite else { return }
        lock.withLock { frameClockOffset = timestamp - hostTime }
    }

    /// A frame is about to be queued for normal recognition: until it is processed
    /// (or dropped), click predictions are stale.
    func frameQueued(
        timestamp: TimeInterval,
        hostTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        lock.withLock {
            queuedFrameCount += 1
            if timestamp.isFinite, hostTime.isFinite { frameClockOffset = timestamp - hostTime }
        }
    }

    /// Queued frames the mailbox coalesced or discarded without processing.
    func queuedFramesDropped(_ count: Int) {
        guard count > 0 else { return }
        lock.withLock { queuedFrameCount = max(queuedFrameCount - count, 0) }
    }

    func frameTimestamp(
        hostTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> TimeInterval? {
        lock.withLock { frameClockOffset.map { hostTime + $0 } }
    }
}
