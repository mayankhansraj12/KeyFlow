import Foundation
import KeyFlowCore

extension GestureCreatorModel {
    func receive(_ snapshot: GestureLiveTouchSnapshot) {
        self.snapshot = snapshot
        if snapshot.phase == .active {
            trails = trailAccumulator.update(with: snapshot)
        } else if snapshot.isTerminal {
            trailAccumulator.reset()
            trails = [:]
        }
        routeRecording(snapshot)
    }

    private func routeRecording(_ snapshot: GestureLiveTouchSnapshot) {
        // A `.stopped` snapshot is handled by `handleInspectionInterruption()`.
        guard snapshot.phase != .stopped else { return }
        if snapshot.phase == .cancelled {
            cancelAttempt(message: "That contact sequence was rejected safely. Lift and retry.")
            return
        }
        if requiresReleaseBeforeRecording, snapshot.phase == .released {
            requiresReleaseBeforeRecording = false
            statusMessage = "Ready — \(currentInstruction)"
            return
        }
        guard isArmed, !requiresReleaseBeforeRecording, let features = snapshot.features else { return }
        if recorder == nil {
            let observedFingerCount = features.placementOrder.count
            guard observedFingerCount >= fingerCount else {
                let remaining = fingerCount - observedFingerCount
                statusMessage =
                    "Place \(remaining) more finger\(remaining == 1 ? "" : "s") without moving yet."
                return
            }
            guard observedFingerCount == fingerCount else {
                cancelAttempt(message: "Too many fingers. Lift every finger and try again.")
                return
            }
            do {
                recorder = try GestureExampleRecorder(expectedFingerCount: fingerCount)
            } catch {
                cancelAttempt(message: "Choose a supported finger count from one to five.")
                return
            }
        }
        guard var activeRecorder = recorder else { return }
        let update = activeRecorder.append(features)
        recorder = activeRecorder
        handle(update)
    }

    private func handle(_ update: GestureRecordingUpdate) {
        switch update {
        case let .recording(frameCount, _):
            statusMessage = "Recording… \(frameCount) frames"
        case let .retry(failure):
            cancelAttempt(message: retryMessage(for: failure))
        case let .accepted(example):
            recorder?.destroy()
            recorder = nil
            isArmed = false
            if stage == .positiveExamples {
                acceptPositiveExample(example)
            }
        }
    }

    private func acceptPositiveExample(_ example: GestureRecordingExample) {
        let intent: GestureRecordingIntent
        if let selectedIntent {
            intent = selectedIntent
        } else {
            do {
                let inference = try GestureIntentInferrer.infer(
                    example,
                    expectedFingerCount: fingerCount
                )
                inferredPattern = inference
                intent = inference.intent
                let preferredActivation = preferredEditingActivation ?? activation
                activation =
                    intent.supportedActivations.contains(preferredActivation)
                    ? preferredActivation
                    : .discrete
                preferredEditingActivation = nil
                if let selectedActionKind,
                    !CustomGestureActionCatalog.compatibleActions(for: activation).contains(selectedActionKind)
                {
                    self.selectedActionKind = nil
                    selectedActionValue = ""
                    selectedKeyStroke = nil
                    saveError =
                        "The previous action is not compatible with the newly learned activation. Choose another action before enabling."
                }
            } catch let error as GestureIntentInferenceError {
                appendAttempt(
                    expectation: .shouldMatch,
                    verdict: .rejected,
                    title: "Pattern could not be learned",
                    detail: inferenceMessage(for: error),
                    metrics: GestureExampleMetrics(example: example)
                )
                statusMessage = inferenceMessage(for: error)
                return
            } catch {
                appendAttempt(
                    expectation: .shouldMatch,
                    verdict: .rejected,
                    title: "Pattern could not be learned",
                    detail: "Record one complete, deliberate gesture and lift every finger.",
                    metrics: GestureExampleMetrics(example: example)
                )
                statusMessage = "Record one complete, deliberate gesture and lift every finger."
                return
            }
        }
        let evaluation = GestureExampleIntentEvaluator.evaluate(
            example,
            intent: intent,
            expectedFingerCount: fingerCount,
            requiredInitialZone: coexistence == .earlyReservation ? earlyReservationZone : nil
        )
        if let issue = evaluation.issue {
            if positiveExamples.isEmpty { inferredPattern = nil }
            appendAttempt(
                expectation: .shouldMatch,
                verdict: .rejected,
                title: "Example rejected",
                detail: issue.creatorMessage,
                metrics: evaluation.metrics
            )
            statusMessage = issue.creatorMessage
            return
        }
        positiveExamples.append(example)
        appendAttempt(
            expectation: .shouldMatch,
            verdict: .accepted,
            title: positiveExamples.count == 1 ? "Pattern learned" : "Teaching example accepted",
            detail:
                positiveExamples.count == 1
                ? "KeyFlow learned \(intent.creatorTitle). Repeat it naturally so the recognition boundary can be verified."
                : "The motion matches the learned \(intent.creatorTitle.lowercased()) pattern.",
            metrics: evaluation.metrics
        )
        let target = GestureDefinitionDeriver.requiredExampleCount(for: intent)
        guard positiveExamples.count >= target else {
            statusMessage =
                "Example \(positiveExamples.count) of \(target) accepted. Record the next example when ready."
            return
        }
        do {
            let derived = try GestureDefinitionDeriver.derive(
                displayName: displayName,
                intent: intent,
                fingerCount: fingerCount,
                positiveExamples: positiveExamples,
                activation: activation,
                coexistence: coexistence,
                initialZone: coexistence == .earlyReservation ? earlyReservationZone : nil,
                shapeRequiredSimilarity: min(
                    max(shapeMatchThresholdPercentage, GestureMatchThresholdControl.range.lowerBound),
                    GestureMatchThresholdControl.range.upperBound
                ) / 100,
                definitionID: editingOriginalDefinition?.id ?? UUID(),
                revision: editingOriginalDefinition?.revision ?? 0,
                userOrder: editingOriginalDefinition?.userOrder ?? 0
            )
            derivedGesture = derived
            finishPositiveQualification(for: derived)
        } catch let error as GestureDerivationError {
            stage = .needsRefinement
            statusMessage = derivationMessage(for: error)
        } catch {
            stage = .needsRefinement
            statusMessage = "KeyFlow could not derive a safe definition from these examples."
        }
    }

    private func finishPositiveQualification(for derivedGesture: DerivedCustomGesture) {
        let conflictReport = conflictReport(for: derivedGesture.compiledGesture)
        let report = GestureTestLabEvaluator.evaluate(
            candidate: derivedGesture.compiledGesture,
            positiveExamples: positiveExamples,
            negativeExamples: [],
            competingGestures: existingCustomGestures,
            conflictReport: conflictReport
        )
        testReport = report
        if let qualification = report.qualification {
            var definition = derivedGesture.definition
            definition.qualification = qualification
            qualifiedDefinition = definition
            stage = .qualified
            statusMessage =
                "Positive examples passed replay and conflict checks. The draft remains disabled and in memory only."
        } else {
            stage = .needsRefinement
            if let conflict = report.conflictReport.conflicts.first(where: {
                $0.severity >= .needsChange
            }) {
                statusMessage = "\(conflict.title): \(conflict.explanation) \(conflict.suggestion)"
            } else {
                statusMessage = report.outcome.failureMessage
            }
        }
    }

    private var existingCustomGestures: [CompiledGesture] {
        RuntimeSnapshot(configuration: appModel.currentConfiguration())
            .compiledCustomGestures.snapshot.gestures
    }

    private func conflictReport(for candidate: CompiledGesture) -> GestureConflictReport {
        let report = GestureConflictAnalyzer.analyze(
            candidate,
            customGestures: existingCustomGestures,
            reservations: appModel.gestureStudioReservations,
            surfaceAspectRatio: positiveExamples.first?.samples.first?.surfaceAspectRatio
                ?? GestureSurfaceAspect.square
        )
        guard let editingOriginalDefinition else { return report }
        return report.introduced(
            comparedTo: appModel.gestureConflictReport(for: editingOriginalDefinition)
        )
    }

    private func cancelAttempt(message: String) {
        recorder?.destroy()
        recorder = nil
        isArmed = false
        requiresReleaseBeforeRecording = false
        statusMessage = message
        if stage == .positiveExamples {
            appendAttempt(
                expectation: .shouldMatch,
                verdict: .rejected,
                title: "Attempt not recorded",
                detail: message,
                metrics: nil
            )
        }
    }

    private func appendAttempt(
        expectation: GestureTestExpectation,
        verdict: GestureCreatorAttemptVerdict,
        title: String,
        detail: String,
        metrics: GestureExampleMetrics?
    ) {
        attemptResults.append(
            GestureCreatorAttemptResult(
                sequenceNumber: nextAttemptSequenceNumber,
                expectation: expectation,
                verdict: verdict,
                title: title,
                detail: detail,
                metrics: metrics
            )
        )
        nextAttemptSequenceNumber += 1
        if attemptResults.count > 24 {
            attemptResults.removeFirst(attemptResults.count - 24)
        }
    }

    func removeLastSuccessfulAttempt(expectation: GestureTestExpectation) {
        guard
            let index = attemptResults.lastIndex(where: {
                $0.expectation == expectation && $0.verdict.isSuccess
            })
        else { return }
        attemptResults.remove(at: index)
    }

    private func derivationMessage(for error: GestureDerivationError) -> String {
        switch error {
        case let .insufficientExamples(required):
            "Record at least \(required) accepted examples."
        case .inconsistentFingerCount:
            "The examples used different finger counts. Use exactly \(fingerCount) fingers."
        case .incompleteExample:
            "One example did not end with a complete lift."
        case let .exampleDoesNotMatchIntent(index):
            "Example \(index + 1) does not match the learned pattern. Discard it and record again."
        case let .initialZoneMismatch(index, expected):
            "Example \(index + 1) did not begin in the \(expected.displayLabel.lowercased()) zone."
        case .earlyReservationRequiresInitialZone:
            "Choose a required start zone for early reservation."
        case .inconsistentContactSequence:
            "Use the same one-by-one lift order in every positive example."
        case .shapeTemplate:
            "The shape examples differ too much. Draw the same path more consistently."
        case .invalidDerivedDefinition:
            "The derived thresholds were outside KeyFlow's safe limits."
        }
    }

    private func retryMessage(for failure: GestureRecordingFailure) -> String {
        switch failure {
        case .wrongFingerCount: "Use exactly \(fingerCount) fingers for every example."
        case .durationExceeded, .frameLimitExceeded: "The attempt exceeded eight seconds. Try again."
        case .releasedWithoutEnoughFrames: "The contact ended too quickly. Try again."
        case .sequenceRegressed, .invalidFeature:
            "The contact sequence changed unexpectedly. Lift and retry."
        case .unsupportedFingerCount: "Choose a supported finger count from one to five."
        case .cancelled: "The recording was cancelled."
        }
    }

    private func inferenceMessage(for error: GestureIntentInferenceError) -> String {
        switch error {
        case .incomplete:
            "The gesture did not finish with a complete lift. Lift every finger before trying again."
        case let .wrongFingerCount(expected, actual):
            "Expected \(expected) fingers, but the recording contained \(actual)."
        case .ambiguousMotion:
            "KeyFlow saw finger movement but no stable group pattern. Make the path, spacing change, rotation, click, or hold more deliberate."
        }
    }
}

private extension GestureTestLabOutcome {
    var failureMessage: String {
        switch self {
        case .passed: "Test Lab passed."
        case .needsMoreExamples: "More examples are required before qualification."
        case .failed: "One or more teaching examples did not replay successfully. Record clearer examples."
        case .ambiguous: "Another gesture matched at the same time. Change the intent or constraints."
        case .conflict: "This gesture conflicts with an enabled KeyFlow gesture. Choose another gesture."
        }
    }
}
