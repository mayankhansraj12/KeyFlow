import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Calibration session and profile regressions")
struct CalibrationSessionRegressionTests {
    private typealias Trace = CalibrationTraceBuilder

    @Test("Attempt exhaustion keeps accepted trials and offers an explicit choice (CA-7)")
    func exhaustionPreservesAcceptedTrials() throws {
        let accepted = Trace.measurement(kind: .tap, rest: 0.05)
        let lastTry = try GestureCalibrationTrial(kind: .tap, expectedFingerCount: 4, attempt: 3)
        var machine = GestureCalibrationStateMachine(trials: [accepted.trial, lastTry])
        let sessionID = UUID()

        _ = machine.handle(.start(sessionID: sessionID))
        _ = machine.handle(.preflightSucceeded(machine.state.context!))
        try complete(&machine, with: accepted)
        _ = machine.handle(.continueAfterFeedback(machine.state.context!))
        _ = machine.handle(.beginCollection(machine.state.context!))
        let failed = try GestureCalibrationMeasurement(trial: lastTry, frames: [])
        _ = machine.handle(.measurementReceived(machine.state.context!, failed))
        _ = machine.handle(
            .evaluationCompleted(machine.state.context!, .retry(.insufficientFrames(minimum: 2, actual: 0))))
        let fallback = machine.handle(.retry(machine.state.context!))

        #expect(fallback.state == .fallback(fallback.state.context!, .attemptLimitReached, persistenceError: nil))
        #expect(machine.acceptedMeasurements == [accepted])
        let defaults = machine.handle(.useDefaults(machine.state.context!))
        #expect(defaults.effects == [.persist(defaults.state.context!, .productionDefaults)])
        let completed = machine.handle(.persistenceSucceeded(machine.state.context!))
        #expect(completed.state == .completed(completed.state.context!, .restoredProductionDefaults))
        #expect(completed.effects == [.cleanup(sessionID: sessionID)])
    }

    @Test("Keeping current settings never persists and reports its own outcome (CA-6, CA-13)")
    func keepCurrentIsDistinctFromDefaults() throws {
        var machine = try reviewingMachine()
        let kept = machine.handle(.keepCurrent(machine.state.context!))

        #expect(kept.state == .completed(kept.state.context!, .keptCurrentSettings))
        #expect(!kept.effects.contains { if case .persist = $0 { true } else { false } })

        var applying = try reviewingMachine()
        _ = applying.handle(.applyCandidate(applying.state.context!))
        let applied = applying.handle(.persistenceSucceeded(applying.state.context!))
        #expect(applied.state == .completed(applied.state.context!, .appliedCalibration))
    }

    @Test("Input conflicts found while preparing block instead of failing internally (CA-12)")
    func preparingConflictBlocks() {
        let trial = Trace.measurement(kind: .tap, rest: 0.05).trial
        var machine = GestureCalibrationStateMachine(trials: [trial])
        let sessionID = UUID()
        _ = machine.handle(.start(sessionID: sessionID))
        _ = machine.handle(.preflightSucceeded(machine.state.context!))

        let blocked = machine.handle(.preflightBlocked(machine.state.context!, .sessionAlreadyActive))

        #expect(blocked.state == .blocked(blocked.state.context!, .sessionAlreadyActive))
        #expect(blocked.effects == [.cleanup(sessionID: sessionID)])
    }

    @Test("A profile from another macOS build or release asks for review (CA-11)")
    func reviewReasonTracksOperatingSystem() throws {
        let profile = try GestureCalibrationProfile(
            thresholds: .productionDefault,
            quality: .acceptable,
            calibratedAt: Date(timeIntervalSince1970: 1_700_000_000),
            operatingSystemMajorVersion: 15,
            operatingSystemBuild: "24F74",
            acceptedTrialCount: 12,
            completedTrialKinds: [.tap]
        )

        #expect(profile.reviewReason(currentMajorVersion: 15, currentBuild: "24F74") == nil)
        #expect(profile.reviewReason(currentMajorVersion: 15, currentBuild: "") == nil)
        #expect(
            profile.reviewReason(currentMajorVersion: 15, currentBuild: "24G84")
                == .operatingSystemUpdated(calibratedBuild: "24F74", currentBuild: "24G84")
        )
        #expect(
            profile.reviewReason(currentMajorVersion: 26, currentBuild: "25A354")
                == .operatingSystemUpgraded(calibratedMajorVersion: 15, currentMajorVersion: 26)
        )
    }

    @Test("Profiles from the previous algorithm fail closed (CA-3, CA-11)")
    func previousProfileVersionFailsClosed() throws {
        let profile = try GestureCalibrationProfile(
            thresholds: .productionDefault,
            quality: .acceptable,
            calibratedAt: Date(timeIntervalSince1970: 1_700_000_000),
            operatingSystemMajorVersion: 15,
            operatingSystemBuild: "24F74",
            acceptedTrialCount: 12,
            completedTrialKinds: [.tap]
        )
        let encoder = JSONEncoder()
        var object = try #require(JSONSerialization.jsonObject(with: encoder.encode(profile)) as? [String: Any])
        object["profileVersion"] = 1
        object["algorithmVersion"] = 1
        let legacy = try JSONSerialization.data(withJSONObject: object)

        #expect(GestureCalibrationProfile.currentProfileVersion == 2)
        #expect(GestureCalibrationProfile.currentAlgorithmVersion == 2)
        #expect(throws: GestureCalibrationProfileError.unsupportedProfileVersion(1)) {
            try JSONDecoder().decode(GestureCalibrationProfile.self, from: legacy)
        }
    }

    private func reviewingMachine() throws -> GestureCalibrationStateMachine {
        let measurement = Trace.measurement(kind: .tap, rest: 0.05)
        var machine = GestureCalibrationStateMachine(trials: [measurement.trial])
        _ = machine.handle(.start(sessionID: UUID()))
        _ = machine.handle(.preflightSucceeded(try context(of: machine)))
        try complete(&machine, with: measurement)
        _ = machine.handle(.continueAfterFeedback(try context(of: machine)))
        let analysis = GestureCalibrationAnalyzer.analyze(
            measurements: [measurement], requirements: .init(minimumAcceptedAttempts: [:]))
        _ = machine.handle(.analysisCompleted(try context(of: machine), analysis))
        return machine
    }

    private func context(of machine: GestureCalibrationStateMachine) throws -> GestureCalibrationContext {
        try #require(machine.state.context)
    }

    private func complete(
        _ machine: inout GestureCalibrationStateMachine, with measurement: GestureCalibrationMeasurement
    ) throws {
        _ = machine.handle(.beginCollection(try context(of: machine)))
        _ = machine.handle(.measurementReceived(try context(of: machine), measurement))
        _ = machine.handle(
            .evaluationCompleted(try context(of: machine), GestureCalibrationTrialEvaluator.evaluate(measurement))
        )
    }
}
