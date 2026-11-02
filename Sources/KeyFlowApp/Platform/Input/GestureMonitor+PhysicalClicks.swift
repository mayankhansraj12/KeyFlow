import Foundation
import KeyFlowCore

extension GestureMonitor {
    /// Decides and delivers a click on the main actor, exactly as the event tap
    /// would: the decision comes from `physicalClickGate`, never from waiting
    /// on recognition. An up is consumed when its down was. `timestamp` is in
    /// the touch-frame clock; nil converts the current host time.
    @discardableResult
    func handlePhysicalClick(
        fingerCount: Int,
        phase: GesturePhysicalClickPhase,
        timestamp: TimeInterval? = nil
    ) -> Bool {
        guard GestureFrame.supportedContactCounts.contains(fingerCount), phase != .none else {
            return false
        }
        let route = inputRouter.mode
        let consumes =
            phase == .down
            ? physicalClickGate.consumesClick(fingerCount: fingerCount, route: route, timestamp: timestamp)
            : consumedClickFingerCount == fingerCount
        consumedClickFingerCount = phase == .down && consumes ? fingerCount : nil
        receivePhysicalClick(
            GesturePhysicalClick(
                fingerCount: fingerCount,
                phase: phase,
                consumesNativeClick: consumes,
                route: route,
                timestamp: timestamp
            )
        )
        return consumes
    }

    /// Applies a click whose consumption the event tap has already decided.
    func receivePhysicalClick(_ click: GesturePhysicalClick) {
        guard GestureFrame.supportedContactCounts.contains(click.fingerCount),
            click.phase != .none,
            click.route == inputRouter.mode
        else { return }
        let frameTime = click.timestamp ?? physicalClickGate.frameTimestamp()
        switch inputRouter.mode {
        case .calibrating:
            return

        case let .inspecting(sessionID):
            // Inspection never executes; every click is projected for feedback,
            // whether or not the armed capture consumed the native click.
            let timestamp = frameTime ?? lastExclusiveFrameTimestamp ?? 0
            let recognition = inspectionRecognizer.processPhysicalClick(
                fingerCount: click.fingerCount,
                phase: click.phase,
                timestamp: timestamp
            )
            guard var projector = liveTouchProjector, projector.sessionID == sessionID else {
                return
            }
            if let snapshot = projector.projectPhysicalClick(
                phase: click.phase,
                recognition: recognition,
                timestamp: timestamp
            ) {
                onLiveTouchSnapshot?(snapshot)
            }
            liveTouchProjector = projector

        case .normal:
            receiveNormalRecognition(
                normalRecognitionEngine.processPhysicalClick(
                    fingerCount: click.fingerCount,
                    phase: click.phase,
                    timestamp: frameTime,
                    consumesNativeClick: click.consumesNativeClick
                ),
                consumedClickDown: click.phase == .down && click.consumesNativeClick
            )
        }
    }

    func handleCalibrationPhysicalClick(_ event: GestureCalibrationClickEvent) -> Bool {
        guard
            case let .calibrating(
                sessionID,
                trialID,
                _,
                expectedFingerCount
            ) = inputRouter.mode,
            event.sessionID == sessionID,
            event.trialID == trialID,
            event.fingerCount == expectedFingerCount,
            let calibrationCapture,
            calibrationCapture.sessionID == sessionID,
            calibrationCapture.trial.id == trialID
        else { return false }
        let snapshot = calibrationCapture.receivePhysicalClick(
            phase: event.phase,
            fingerCount: event.fingerCount
        )
        onCalibrationSnapshot?(snapshot)
        return true
    }
}

/// Follows a click the normal route consumed for a custom candidate until that
/// candidate wins or fails. A failure is reported once, so the event tap can hand
/// the click back to the system, only when nothing in the lifecycle may have
/// acted (no custom winner, no built-in event that starts an action) and the
/// lifecycle consumed exactly one click-down: replaying one click of several
/// would change what the user did.
struct ConsumedClickOutcome {
    private var consumedDowns = 0
    private var isAwaitingOutcome = false
    private var mayHaveActed = false

    mutating func reset() {
        self = ConsumedClickOutcome()
    }

    /// Returns true when the consumed click's candidate failed without any action.
    mutating func observe(_ result: NormalGestureRecognitionResult, consumedClickDown: Bool = false) -> Bool {
        defer { if result.contactCount == 0 { reset() } }
        let arbitration = result.customUpdate?.arbitration
        if arbitration?.hasWinner == true || result.fixedEvents.contains(where: \.mayHaveActed) {
            mayHaveActed = true
        }
        if consumedClickDown {
            consumedDowns += 1
            isAwaitingOutcome = true
        }
        guard isAwaitingOutcome else { return false }
        let failed =
            switch arbitration {
            case .committed, .changed, .ended: false
            case .ambiguous, .cancelled, .noMatch: true
            case let .possible(summaries): summaries.isEmpty
            // No live candidate took a consumed click-down: it was mispredicted.
            case nil: consumedClickDown || result.contactCount == 0
            }
        guard failed || mayHaveActed else { return false }
        isAwaitingOutcome = false
        return failed && !mayHaveActed && consumedDowns == 1
    }
}

extension GestureRecognitionEvent {
    /// Events that start or advance a built-in action when mapped.
    fileprivate var mayHaveActed: Bool {
        switch self {
        case .discrete, .verticalChanged, .horizontalBegan, .horizontalChanged: true
        case .verticalEnded, .verticalCancelled, .horizontalEnded, .horizontalCancelled: false
        }
    }
}
