import Foundation
import KeyFlowCore

@testable import KeyFlowApp

/// Drives a calibration model against an in-memory configuration store, the
/// mock runtime, and scripted routing sessions. Nothing touches user files.
@MainActor
final class CalibrationHarness {
    static let summary = GestureCalibrationReplaySummary(
        evaluatedTrialCount: 4,
        intentionalTrialCount: 2,
        acceptedIntentionalTrialCount: 2,
        negativeControlCount: 2,
        falsePositiveCount: 0,
        wrongDirectionCount: 0,
        wrongAxisCount: 0,
        duplicateTerminalEventCount: 0,
        eventOverflowCount: 0,
        cancellationCount: 0,
        rejectedIntentionalTrialCount: 0,
        commits: [.init(axis: .vertical, latency: 0.04, travel: 0.007)]
    )

    static var testTiming: GestureCalibrationTiming {
        var timing = GestureCalibrationTiming.standard
        timing.idleTimeout = .seconds(60)
        timing.acquisitionRetryDelay = .milliseconds(10)
        return timing
    }

    let store = InMemoryCalibrationStore()
    let runtime = MockRuntimeController()
    let appModel: AppModel
    let script: CalibrationSessionScript
    let model: GestureCalibrationModel

    init(
        trials: [GestureCalibrationTrial]? = nil,
        timing: GestureCalibrationTiming = testTiming,
        existingProfile: Bool = false,
        useRuntimeSessions: Bool = false,
        acquisitionFailures: Int = 0,
        start: Bool = true
    ) throws {
        appModel = AppModel(
            repository: store,
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            runtime: runtime
        )
        runtime.onMultitouchStatus?(.running)
        if existingProfile {
            var settings = GestureSettings.default
            settings.calibrationProfile = try GestureCalibrationProfile(
                thresholds: GestureRecognitionThresholds(verticalActivationDistance: 0.005),
                quality: .good,
                calibratedAt: Date(timeIntervalSince1970: 1_700_000_000),
                operatingSystemMajorVersion: 15,
                operatingSystemBuild: "24F74",
                acceptedTrialCount: 10,
                completedTrialKinds: [.tap]
            )
            appModel.installPersistedGestureSettings(settings, revision: 1)
        }
        script = CalibrationSessionScript(failures: acquisitionFailures)
        model = GestureCalibrationModel(
            appModel: appModel,
            mode: .quick,
            trials: try trials ?? [GestureCalibrationTrial(kind: .tap, expectedFingerCount: 4)],
            timing: timing,
            sessionFactory: useRuntimeSessions ? nil : script.factory
        )
        if start { model.startIfNeeded() }
    }

    var failure: GestureCalibrationFailure? {
        guard case let .failed(_, failure) = model.state else { return nil }
        return failure
    }

    var isCollecting: Bool {
        if case .collecting = model.state { return true }
        return false
    }

    func send(
        contactCount: Int,
        release: Bool = false,
        reachedExpected: Bool = false,
        awaitingCleanStart: Bool = false
    ) {
        guard let context = model.state.context, let trial = model.currentTrial else { return }
        runtime.onCalibrationSnapshot?(
            GestureCalibrationLiveSnapshot(
                sessionID: context.sessionID,
                trialID: trial.id,
                contactCount: contactCount,
                elapsed: 0,
                maximumMovement: 0,
                recognitionPhase: release ? .released : .undecided,
                didRelease: release,
                didCompletePhysicalClick: false,
                reachedExpectedContacts: reachedExpected,
                awaitingCleanStart: awaitingCleanStart
            )
        )
    }

    /// Releases a complete tap and waits for its accepted feedback.
    func completeTap() async {
        send(contactCount: 0, release: true, reachedExpected: true)
        await wait {
            if case .feedback(_, _, .accepted, _, _) = self.model.state { return true }
            return false
        }
    }

    func reachReview() async {
        await completeTap()
        model.advance()
        await wait { self.model.candidate != nil }
    }

    /// Polls main-actor state until `condition` holds or ten seconds pass. It
    /// returns as soon as the condition holds; the ceiling only matters under
    /// sanitizers on a loaded CI runner.
    func wait(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

@MainActor
final class CalibrationSessionScript {
    private(set) var sessions: [ScriptedCalibrationSession] = []
    private var remainingFailures: Int

    init(failures: Int) {
        remainingFailures = failures
    }

    var factory: GestureCalibrationSessionFactory {
        { [self] sessionID, trial in
            if remainingFailures > 0 {
                remainingFailures -= 1
                throw GestureInputRoutingError.sessionAlreadyActive
            }
            let session = ScriptedCalibrationSession(sessionID: sessionID, trial: trial)
            sessions.append(session)
            return session
        }
    }
}

/// Returns a real captured tap for usable attempts, an empty sample on a
/// trial's last attempt, and a timed-out sample when the model times out.
@MainActor
final class ScriptedCalibrationSession: GestureCalibrationSessionControlling {
    let sessionID: UUID
    var onInterrupted: (@MainActor () -> Void)?
    private(set) var trial: GestureCalibrationTrial
    private(set) var finishCount = 0

    init(sessionID: UUID, trial: GestureCalibrationTrial) {
        self.sessionID = sessionID
        self.trial = trial
    }

    func prepare(trial: GestureCalibrationTrial) throws {
        self.trial = trial
    }

    func measurement(timedOut: Bool) throws -> GestureCalibrationMeasurement {
        if timedOut || trial.attempt == GestureCalibrationTrial.maximumAttempt {
            return try GestureCalibrationMeasurement(trial: trial, frames: [], timedOut: timedOut)
        }
        let capture = GestureCalibrationCapture(sessionID: sessionID, trial: trial)
        let counts = Array(1...trial.expectedFingerCount) + [trial.expectedFingerCount, trial.expectedFingerCount, 0]
        for (offset, count) in counts.enumerated() {
            let samples = (0..<count).map {
                TouchSample(identifier: Int32($0 + 1), x: 0.4 + Double($0) * 0.05, y: 0.5)
            }
            _ = capture.receive(samples: samples, timestamp: Double(offset) * 0.03)
        }
        return try capture.measurement()
    }

    func finish() {
        finishCount += 1
    }
}

actor InMemoryCalibrationStore: ConfigurationStoring {
    private var saves: [KeyFlowConfiguration] = []

    func load() async throws -> KeyFlowConfiguration { .init() }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        saves.append(configuration)
    }

    func saveCount() -> Int { saves.count }
}
