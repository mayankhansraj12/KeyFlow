import Foundation
import KeyFlowCore

@testable import KeyFlowApp

@MainActor
final class MockRuntimeController: RuntimeControlling {
    var normalGestureRecognitionMetrics: NormalGestureRecognitionMetrics = .zero
    var onMapping: ((Mapping) -> Void)?
    var onKeyboardStatus: ((KeyboardEngineStatus) -> Void)?
    var onMultitouchStatus: ((MultitouchProviderStatus) -> Void)?
    var onContactCountChanged: ((Int) -> Void)?
    var onContinuousVolume: ((Mapping, Int) -> Void)?
    var onContinuousVolumeEnded: ((Mapping) -> Void)?
    var onInteractiveWindowSwitcher: ((Mapping, GestureRecognitionEvent) -> Void)?
    var onCustomGesture: ((CustomGestureExecutionRequest) -> Void)?
    var onCalibrationSnapshot: ((GestureCalibrationLiveSnapshot) -> Void)?
    var onLiveTouchSnapshot: ((GestureLiveTouchSnapshot) -> Void)?
    var startCount = 0
    var stopCount = 0
    var snapshots: [RuntimeSnapshot] = []
    var pausedValues: [Bool] = []
    var lastInspectionSessionID: UUID?
    var inspectionFinishCount = 0
    var inspectionClickCaptures: [Int?] = []
    var inputRecoveries: [KeyboardTapRecovery] = []
    var sleepSuspensionCount = 0
    var multitouchRestartCount = 0
    private weak var activeCalibrationSession: MockGestureCalibrationSession?

    func start() { startCount += 1 }
    func stop() { stopCount += 1 }
    func update(snapshot: RuntimeSnapshot) { snapshots.append(snapshot) }
    func setPaused(_ paused: Bool) { pausedValues.append(paused) }
    func recoverInput(keyboard: KeyboardTapRecovery) { inputRecoveries.append(keyboard) }
    func suspendInputForSystemSleep() { sleepSuspensionCount += 1 }
    func restartMultitouch() { multitouchRestartCount += 1 }

    func beginGestureCalibration(
        sessionID: UUID,
        trial: GestureCalibrationTrial
    ) throws -> any GestureCalibrationSessionControlling {
        let session = MockGestureCalibrationSession(sessionID: sessionID, trial: trial)
        activeCalibrationSession = session
        return session
    }

    /// Simulates the runtime ending the active calibration route externally.
    func interruptActiveCalibration() {
        activeCalibrationSession?.onInterrupted?()
    }

    func beginGestureInspection(
        sessionID: UUID,
        maximumFramesPerSecond _: Int
    ) throws -> any GestureInspectionSessionControlling {
        lastInspectionSessionID = sessionID
        return MockGestureInspectionSession(
            sessionID: sessionID,
            onClickCapture: { [weak self] fingerCount in
                self?.inspectionClickCaptures.append(fingerCount)
            },
            onFinish: { [weak self] in
                self?.inspectionFinishCount += 1
            }
        )
    }
}

@MainActor
private final class MockGestureInspectionSession: GestureInspectionSessionControlling {
    let sessionID: UUID
    private let onClickCapture: (Int?) -> Void
    private let onFinish: () -> Void
    private var isFinished = false

    init(
        sessionID: UUID,
        onClickCapture: @escaping (Int?) -> Void,
        onFinish: @escaping () -> Void
    ) {
        self.sessionID = sessionID
        self.onClickCapture = onClickCapture
        self.onFinish = onFinish
    }

    func setPhysicalClickCapture(fingerCount: Int?) {
        guard !isFinished else { return }
        onClickCapture(fingerCount)
    }

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        onFinish()
    }
}

@MainActor
private final class MockGestureCalibrationSession: GestureCalibrationSessionControlling {
    let sessionID: UUID
    var onInterrupted: (@MainActor () -> Void)?
    private var trial: GestureCalibrationTrial

    init(sessionID: UUID, trial: GestureCalibrationTrial) {
        self.sessionID = sessionID
        self.trial = trial
    }

    func prepare(trial: GestureCalibrationTrial) throws {
        self.trial = trial
    }

    func measurement(timedOut: Bool) throws -> GestureCalibrationMeasurement {
        try GestureCalibrationMeasurement(trial: trial, frames: [], timedOut: timedOut)
    }

    func finish() {}
}
