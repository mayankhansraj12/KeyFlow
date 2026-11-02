import Foundation
import KeyFlowCore

extension AppModel {
    func handleCustomGestureExecution(_ request: CustomGestureExecutionRequest) {
        guard !isPaused, !isRecording else {
            cancelCustomContinuousAction()
            return
        }
        switch request.phase {
        case .discrete:
            // Continuous activations only stream phases, and the window
            // switcher has no discrete form: never execute either as one step.
            guard request.activation == .discrete || request.activation == .staged,
                request.action.kind != .windowSwitcher
            else { return }
            Task { @MainActor [weak self] in
                await self?.executeCustomGesture(request)
            }
        case .began, .changed, .ended, .cancelled:
            switch request.activation {
            case .continuousOneAxis:
                handleCustomVolume(request)
            case .continuousTwoAxis:
                handleCustomWindowSwitcher(request)
            case .discrete, .staged:
                break
            }
        }
    }

    func executeCustomGesture(
        _ request: CustomGestureExecutionRequest
    ) async {
        guard !isPaused, !isRecording, request.phase == .discrete else { return }
        let startedAt = Date()
        do {
            if request.action.kind == .volumeUp || request.action.kind == .volumeDown {
                try actionExecutor.executeContinuousVolume(
                    request.action,
                    stepCount: 1,
                    stepPercentage: gestureSettings.volumePreferences.stepPercentage
                )
            } else {
                try await actionExecutor.execute(
                    request.action,
                    screenshotStorage: gestureSettings.screenshotStorage
                )
            }
            appendCustomGestureActivity(request, startedAt: startedAt, outcome: .succeeded)
        } catch {
            KeyFlowLog.actions.error(
                "Custom gesture action failed: \(error.localizedDescription, privacy: .private)"
            )
            appendCustomGestureActivity(
                request,
                startedAt: startedAt,
                outcome: .failed(error.localizedDescription)
            )
        }
    }

    private func handleCustomVolume(_ request: CustomGestureExecutionRequest) {
        switch request.phase {
        case .began:
            customVolumeAccumulator.reset()
            customContinuousStartedAt = .now
            customContinuousFailure = nil
        case .changed, .ended:
            processCustomVolumeMotion(request)
            if request.phase == .ended { finishCustomContinuousAction(request) }
        case .cancelled:
            cancelCustomContinuousAction()
        case .discrete:
            break
        }
    }

    private func processCustomVolumeMotion(_ request: CustomGestureExecutionRequest) {
        guard let direction = request.translationDirection,
            direction != .any,
            let motion = request.motion
        else { return }
        let projectedDelta = direction.projectedComponent(of: motion.delta)
        let adjustments = customVolumeAccumulator.process(
            .verticalChanged(fingerCount: request.fingerCount, deltaY: projectedDelta),
            preferences: gestureSettings.volumePreferences
        )
        for adjustment in adjustments {
            let movesForward =
                adjustment.trigger == .fourFingerSwipeUp
                || adjustment.trigger == .fiveFingerSwipeUp
            let kind = customVolumeActionKind(
                assigned: request.action.kind,
                movesForward: movesForward
            )
            do {
                try actionExecutor.executeContinuousVolume(
                    ActionDefinition(kind: kind, value: ""),
                    stepCount: adjustment.stepCount,
                    stepPercentage: gestureSettings.volumePreferences.stepPercentage
                )
            } catch {
                recordCustomContinuousFailure(error)
            }
        }
    }

    private func customVolumeActionKind(
        assigned: ActionKind,
        movesForward: Bool
    ) -> ActionKind {
        let forward = assigned == .volumeDown ? ActionKind.volumeDown : .volumeUp
        guard !movesForward else { return forward }
        return forward == .volumeUp ? .volumeDown : .volumeUp
    }

    private func handleCustomWindowSwitcher(_ request: CustomGestureExecutionRequest) {
        let translation = request.motion?.translation ?? .zero
        do {
            switch request.phase {
            case .began:
                customContinuousStartedAt = .now
                customContinuousFailure = nil
                customWindowSwitcherSession = try windowSwitcher.begin(
                    translationX: translation.x,
                    translationY: translation.y
                )
            case .changed:
                guard let session = customWindowSwitcherSession else { return }
                windowSwitcher.update(
                    session,
                    translationX: translation.x,
                    translationY: translation.y
                )
            case .ended:
                guard let session = customWindowSwitcherSession else { return }
                let startedAt = customContinuousStartedAt
                resetCustomContinuousState()
                // A window list that is still loading is awaited briefly, so the result can
                // arrive after a later gesture has already begun.
                windowSwitcher.finish(session, translationX: translation.x, translationY: translation.y) {
                    [weak self] result in
                    self?.recordCustomWindowSwitcherFinish(result, request: request, startedAt: startedAt)
                }
            case .cancelled:
                cancelCustomContinuousAction()
            case .discrete:
                break
            }
        } catch {
            if let session = customWindowSwitcherSession { windowSwitcher.cancel(session) }
            customWindowSwitcherSession = nil
            recordCustomContinuousFailure(error)
            finishCustomContinuousAction(request)
        }
    }

    private func recordCustomWindowSwitcherFinish(
        _ result: Result<Bool, any Error>,
        request: CustomGestureExecutionRequest,
        startedAt: Date?
    ) {
        guard let startedAt else { return }
        // Only a real activation is a success; an interrupted or superseded session is not.
        switch result {
        case .success(true):
            appendCustomGestureActivity(request, startedAt: startedAt, outcome: .succeeded)
        case .success(false):
            break
        case let .failure(error):
            KeyFlowLog.actions.error(
                "Continuous custom gesture failed: \(error.localizedDescription, privacy: .private)"
            )
            appendCustomGestureActivity(request, startedAt: startedAt, outcome: .failed(error.localizedDescription))
        }
    }

    private func recordCustomContinuousFailure(_ error: any Error) {
        guard customContinuousFailure == nil else { return }
        customContinuousFailure = error.localizedDescription
        KeyFlowLog.actions.error(
            "Continuous custom gesture failed: \(error.localizedDescription, privacy: .private)"
        )
    }

    private func finishCustomContinuousAction(_ request: CustomGestureExecutionRequest) {
        guard let startedAt = customContinuousStartedAt else {
            cancelCustomContinuousAction()
            return
        }
        let outcome: ActivityRecord.Outcome =
            customContinuousFailure.map(
                ActivityRecord.Outcome.failed
            ) ?? .succeeded
        appendCustomGestureActivity(request, startedAt: startedAt, outcome: outcome)
        resetCustomContinuousState()
    }

    private func cancelCustomContinuousAction() {
        if let session = customWindowSwitcherSession { windowSwitcher.cancel(session) }
        resetCustomContinuousState()
    }

    private func resetCustomContinuousState() {
        customWindowSwitcherSession = nil
        customVolumeAccumulator.reset()
        customContinuousStartedAt = nil
        customContinuousFailure = nil
    }

    private func appendCustomGestureActivity(
        _ request: CustomGestureExecutionRequest,
        startedAt: Date,
        outcome: ActivityRecord.Outcome
    ) {
        appendActivity(
            ActivityRecord(
                timestamp: startedAt,
                mappingName: request.displayName,
                trigger: "\(request.fingerCount)-finger custom gesture",
                action: request.action.kind.displayName,
                outcome: outcome
            )
        )
    }
}
