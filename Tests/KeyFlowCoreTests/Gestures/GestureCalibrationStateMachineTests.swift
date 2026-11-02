import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Gesture calibration state machine")
struct GestureCalibrationStateMachineTests {
    @Test("The complete lifecycle produces explicit effects and one cleanup")
    func happyPath() throws {
        let measurement = GestureCalibrationFixtures.completeMeasurements().first {
            $0.trial.kind == .tap
        }!
        var machine = GestureCalibrationStateMachine(trials: [measurement.trial])
        let sessionID = UUID()

        let start = machine.handle(.start(sessionID: sessionID))
        #expect(start.disposition == .accepted)
        #expect(start.effects == [.runPreflight(start.state.context!)])

        var context = machine.state.context!
        let preflight = machine.handle(.preflightSucceeded(context))
        #expect(preflight.effects == [.prepareTrial(preflight.state.context!, measurement.trial)])

        context = machine.state.context!
        let collecting = machine.handle(.beginCollection(context))
        #expect(collecting.effects == [.beginCapture(collecting.state.context!, measurement.trial)])

        context = machine.state.context!
        let evaluating = machine.handle(.measurementReceived(context, measurement))
        #expect(evaluating.effects == [.evaluate(evaluating.state.context!, measurement)])

        context = machine.state.context!
        let feedback = machine.handle(
            .evaluationCompleted(context, GestureCalibrationTrialEvaluator.evaluate(measurement))
        )
        guard case .feedback(_, _, .accepted, completed: 1, total: 1) = feedback.state else {
            Issue.record("Expected accepted feedback")
            return
        }

        context = machine.state.context!
        let analyzing = machine.handle(.continueAfterFeedback(context))
        #expect(analyzing.effects == [.analyze(analyzing.state.context!, [measurement])])

        let analysis = GestureCalibrationAnalyzer.analyze(
            measurements: GestureCalibrationFixtures.completeMeasurements()
        )
        guard case let .ready(candidate) = analysis else {
            Issue.record("Expected fixture calibration to qualify")
            return
        }
        context = machine.state.context!
        let reviewing = machine.handle(.analysisCompleted(context, analysis))
        #expect(reviewing.state == .reviewing(reviewing.state.context!, candidate, persistenceError: nil))

        context = machine.state.context!
        let applying = machine.handle(.applyCandidate(context))
        #expect(
            applying.effects
                == [
                    .persist(
                        applying.state.context!,
                        .candidate(candidate)
                    )
                ]
        )

        context = machine.state.context!
        let cancelledDuringPersistence = machine.handle(.cancel(context))
        #expect(cancelledDuringPersistence.disposition == .rejectedInvalidState)
        #expect(cancelledDuringPersistence.effects.isEmpty)
        #expect(cancelledDuringPersistence.state == applying.state)

        let completed = machine.handle(.persistenceSucceeded(context))
        #expect(completed.effects == [.cleanup(sessionID: sessionID)])
        #expect(completed.state.isTerminal)

        let duplicate = machine.handle(.cancel(completed.state.context!))
        #expect(duplicate.disposition == .rejectedInvalidState)
        #expect(duplicate.effects.isEmpty)
    }

    @Test("A callback from an older generation cannot mutate current state")
    func staleCallback() {
        let trial = GestureCalibrationFixtures.completeMeasurements()[1].trial
        var machine = GestureCalibrationStateMachine(trials: [trial])
        let started = machine.handle(.start(sessionID: UUID()))
        let staleContext = started.state.context!
        _ = machine.handle(.preflightSucceeded(staleContext))
        let currentState = machine.state

        let stale = machine.handle(.preflightBlocked(staleContext, .providerUnavailable))

        #expect(stale.disposition == .ignoredStaleCallback)
        #expect(stale.effects.isEmpty)
        #expect(machine.state == currentState)
    }

    @Test("Three rejected attempts fall back for review instead of discarding the session")
    func retryLimit() throws {
        let trial = try GestureCalibrationTrial(
            kind: .tap,
            expectedFingerCount: 4,
            attempt: 3
        )
        let source = GestureCalibrationFixtures.completeMeasurements()[1]
        let measurement = try GestureCalibrationMeasurement(
            trial: trial,
            frames: source.frames,
            observedEvents: []
        )
        var machine = GestureCalibrationStateMachine(trials: [trial])
        let sessionID = UUID()

        _ = machine.handle(.start(sessionID: sessionID))
        _ = machine.handle(.preflightSucceeded(machine.state.context!))
        _ = machine.handle(.beginCollection(machine.state.context!))
        _ = machine.handle(.measurementReceived(machine.state.context!, measurement))
        _ = machine.handle(
            .evaluationCompleted(machine.state.context!, .retry(.missingRecognitionEvents))
        )
        let fallback = machine.handle(.retry(machine.state.context!))

        // CA-7: exhaustion keeps the session (and its accepted trials) for an
        // explicit keep, restore, or recalibrate choice; no capture is re-armed.
        #expect(fallback.state == .fallback(fallback.state.context!, .attemptLimitReached, persistenceError: nil))
        #expect(fallback.effects.isEmpty)
        let kept = machine.handle(.keepCurrent(machine.state.context!))
        #expect(kept.state == .completed(kept.state.context!, .keptCurrentSettings))
        #expect(kept.effects == [.cleanup(sessionID: sessionID)])
    }

    @Test("A negative-control false positive is retained for analysis instead of retried")
    func negativeControlEvidenceContinues() {
        let measurement = GestureCalibrationFixtures.measurement(
            kind: .diagonalRejection,
            direction: .diagonalUpRight,
            frames: GestureCalibrationFixtures.diagonalFrames()
        )
        #expect(GestureCalibrationTrialEvaluator.evaluate(measurement) == .retry(.falsePositive))
        var machine = GestureCalibrationStateMachine(trials: [measurement.trial])

        _ = machine.handle(.start(sessionID: UUID()))
        _ = machine.handle(.preflightSucceeded(machine.state.context!))
        _ = machine.handle(.beginCollection(machine.state.context!))
        _ = machine.handle(.measurementReceived(machine.state.context!, measurement))
        let feedback = machine.handle(
            .evaluationCompleted(
                machine.state.context!,
                GestureCalibrationTrialEvaluator.evaluate(measurement)
            )
        )

        guard case .feedback(_, _, .accepted, completed: 1, total: 1) = feedback.state else {
            Issue.record("Expected negative evidence to be accepted")
            return
        }
        #expect(machine.acceptedMeasurements == [measurement])
        let analyzing = machine.handle(.continueAfterFeedback(machine.state.context!))
        #expect(analyzing.effects == [.analyze(analyzing.state.context!, [measurement])])
    }

    @Test("A complete plan reaches review even when defaults react to a negative control")
    func negativeEvidenceTunesCandidateWithoutLooping() {
        let measurements = GestureCalibrationFixtures.completeMeasurements()
        var machine = GestureCalibrationStateMachine(trials: measurements.map(\.trial))

        _ = machine.handle(.start(sessionID: UUID()))
        _ = machine.handle(.preflightSucceeded(machine.state.context!))
        for measurement in measurements {
            _ = machine.handle(.beginCollection(machine.state.context!))
            _ = machine.handle(.measurementReceived(machine.state.context!, measurement))
            let feedback = machine.handle(
                .evaluationCompleted(
                    machine.state.context!,
                    GestureCalibrationTrialEvaluator.evaluate(measurement)
                )
            )
            guard case .feedback(_, _, .accepted, _, _) = feedback.state else {
                Issue.record("Expected every labelled measurement to continue")
                return
            }
            _ = machine.handle(.continueAfterFeedback(machine.state.context!))
        }

        guard case .analyzing = machine.state else {
            Issue.record("Expected analysis after the complete plan")
            return
        }
        let result = GestureCalibrationAnalyzer.analyze(measurements: machine.acceptedMeasurements)
        guard case .ready = result else {
            Issue.record("Expected negative evidence to produce a qualified candidate")
            return
        }
        let review = machine.handle(.analysisCompleted(machine.state.context!, result))
        guard case .reviewing = review.state else {
            Issue.record("Expected the tuned candidate review")
            return
        }
    }

    @Test("Unsafe analysis offers defaults instead of retrying an unrelated last trial")
    func analysisFallback() {
        let measurement = GestureCalibrationFixtures.completeMeasurements()[1]
        var machine = GestureCalibrationStateMachine(trials: [measurement.trial])

        _ = machine.handle(.start(sessionID: UUID()))
        _ = machine.handle(.preflightSucceeded(machine.state.context!))
        _ = machine.handle(.beginCollection(machine.state.context!))
        _ = machine.handle(.measurementReceived(machine.state.context!, measurement))
        _ = machine.handle(.evaluationCompleted(machine.state.context!, .accepted(measurement)))
        _ = machine.handle(.continueAfterFeedback(machine.state.context!))
        let fallback = machine.handle(
            .analysisCompleted(machine.state.context!, .needsRetry(.candidateRegressed))
        )

        #expect(
            fallback.state
                == .fallback(
                    fallback.state.context!,
                    .candidateRegressed,
                    persistenceError: nil
                )
        )
        let defaults = machine.handle(.useDefaults(machine.state.context!))
        #expect(
            defaults.effects
                == [.persist(defaults.state.context!, .productionDefaults)]
        )
    }

    @Test("Cancel is fail-open from collection and cleanup is idempotent")
    func cancellation() {
        let trial = GestureCalibrationFixtures.completeMeasurements()[1].trial
        var machine = GestureCalibrationStateMachine(trials: [trial])
        let sessionID = UUID()

        _ = machine.handle(.start(sessionID: sessionID))
        _ = machine.handle(.preflightSucceeded(machine.state.context!))
        _ = machine.handle(.beginCollection(machine.state.context!))
        let cancelled = machine.handle(.cancel(machine.state.context!))

        #expect(cancelled.state == .cancelled(cancelled.state.context!))
        #expect(cancelled.effects == [.cleanup(sessionID: sessionID)])
        let repeated = machine.handle(.cancel(cancelled.state.context!))
        #expect(repeated.effects.isEmpty)
    }

    @Test("An empty trial plan cannot start")
    func emptyPlan() {
        var machine = GestureCalibrationStateMachine(trials: [])
        let transition = machine.handle(.start(sessionID: UUID()))

        #expect(transition.disposition == .rejectedEmptyPlan)
        #expect(transition.state == .idle)
        #expect(transition.effects.isEmpty)
    }
}
