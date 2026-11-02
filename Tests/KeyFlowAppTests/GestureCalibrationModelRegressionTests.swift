import Foundation
import Testing

@testable import KeyFlowApp
@testable import KeyFlowCore

@Suite("Calibration model regressions", .serialized)
@MainActor
struct GestureCalibrationModelRegressionTests {
    @Test("Input is released after the last capture; review ignores lifecycle events (CA-9)")
    func releasesInputAfterLastCapture() async throws {
        let harness = try CalibrationHarness()
        await harness.completeTap()
        harness.model.advance()
        await harness.wait { harness.model.candidate != nil }

        #expect(harness.script.sessions.first?.finishCount == 1)
        harness.model.handleLifecycleInterruption()
        #expect(harness.model.candidate != nil)
        #expect(harness.model.candidate?.quality == .defaultRecommended)
    }

    @Test("Next ignores a pointer finger but waits for the gesture's fingers to lift (CA-1)")
    func nextGatesOnExpectedContacts() async throws {
        let harness = try CalibrationHarness()
        await harness.completeTap()

        harness.send(contactCount: 1)
        #expect(harness.model.canAdvance)
        harness.send(contactCount: 4)
        #expect(!harness.model.canAdvance)
        harness.send(contactCount: 3)
        #expect(harness.model.canAdvance)
    }

    @Test("A step that starts with fingers down asks for a lift, then restores its instruction (CA-1)")
    func liftPromptWhileAwaitingCleanStart() throws {
        let harness = try CalibrationHarness()
        let instruction = try #require(harness.model.currentTrial?.instructionDetail)

        harness.send(contactCount: 1, awaitingCleanStart: true)
        #expect(harness.model.statusMessage != instruction)
        harness.send(contactCount: 0, release: true)
        #expect(harness.model.statusMessage == instruction)
        #expect(harness.isCollecting)
    }

    @Test("A runtime interruption ends the session with the matching reason (XC-1)")
    func routeInterruptionEndsSession() async throws {
        let paused = try CalibrationHarness(useRuntimeSessions: true)
        paused.runtime.interruptActiveCalibration()
        #expect(paused.failure == .lifecycleInterrupted)

        let reconfigured = try CalibrationHarness(useRuntimeSessions: true)
        reconfigured.appModel.installPersistedGestureSettings(.default, revision: 7)
        reconfigured.runtime.interruptActiveCalibration()
        #expect(reconfigured.failure == .configurationChanged)

        let stopped = try CalibrationHarness(useRuntimeSessions: true)
        stopped.runtime.onMultitouchStatus?(.failed(.startFailed))
        stopped.runtime.interruptActiveCalibration()
        #expect(stopped.failure == .providerStopped)
    }

    @Test("Sleep, lock, or minimize cancels capture and releases input (CA-9)")
    func lifecycleEventsCancelCapture() async throws {
        let harness = try CalibrationHarness()

        harness.model.handleLifecycleInterruption()

        #expect(harness.failure == .lifecycleInterrupted)
        #expect(harness.script.sessions.first?.finishCount == 1)
    }

    @Test("The trial clock starts when the expected contacts land (CA-7)")
    func trialClockStartsAtExpectedContacts() async throws {
        let shortTrial = try GestureCalibrationTrial(kind: .tap, expectedFingerCount: 4, maximumDuration: 0.2)
        let harness = try CalibrationHarness(trials: [shortTrial])

        try await Task.sleep(for: .milliseconds(350))
        #expect(harness.isCollecting)
        harness.send(contactCount: 4, reachedExpected: true)
        await harness.wait { harness.model.retryReason != nil }

        #expect(harness.model.retryReason == .timedOut)
    }

    @Test("Exhausted attempts fall back with accepted trials kept (CA-7)")
    func exhaustedAttemptsFallBack() async throws {
        let first = try GestureCalibrationTrial(kind: .tap, expectedFingerCount: 4)
        let last = try GestureCalibrationTrial(kind: .tap, expectedFingerCount: 3, attempt: 3)
        let harness = try CalibrationHarness(trials: [first, last])
        await harness.completeTap()
        harness.model.advance()
        harness.send(contactCount: 0, release: true, reachedExpected: true)
        await harness.wait { harness.model.retryReason != nil }

        harness.model.retry()

        #expect(harness.model.analysisFailureReason == .attemptLimitReached)
        #expect(harness.model.acceptedTrialCount == 1)
        #expect(harness.model.progress.completed == 1)
        #expect(harness.script.sessions.first?.finishCount == 1)
    }

    @Test("A step without contact restores normal input after the idle limit (CA-9)")
    func idleStepRestoresInput() async throws {
        var timing = GestureCalibrationTiming.standard
        timing.idleTimeout = .milliseconds(100)
        let harness = try CalibrationHarness(timing: timing)

        await harness.wait { harness.failure != nil }

        #expect(harness.failure == .preparationTimedOut)
        #expect(harness.script.sessions.first?.finishCount == 1)
    }

    @Test("Busy gesture input blocks the session instead of an internal error (CA-12)")
    func busyInputBlocks() async throws {
        let busy = try CalibrationHarness(acquisitionFailures: 2)
        await busy.wait { busy.model.state.isTerminal }
        guard case .blocked(_, .sessionAlreadyActive) = busy.model.state else {
            Issue.record("Expected a blocked session, got \(busy.model.state)")
            return
        }

        let released = try CalibrationHarness(acquisitionFailures: 1)
        await released.wait { released.isCollecting }
        #expect(released.isCollecting)
    }

    @Test("Keep Current leaves an applied profile and never saves (CA-6)")
    func keepCurrentLeavesProfile() async throws {
        let harness = try CalibrationHarness(existingProfile: true)
        await harness.reachReview()

        harness.model.keepCurrentSettings()

        #expect(harness.model.state == .completed(harness.model.state.context!, .keptCurrentSettings))
        #expect(harness.appModel.gestureSettings.calibrationProfile != nil)
        #expect(await harness.store.saveCount() == 0)
    }

    @Test("Removing a calibration cannot be cancelled mid-save and reports defaults (CA-6, CA-13)")
    func removeCalibrationRestoresDefaults() async throws {
        let harness = try CalibrationHarness(existingProfile: true)
        await harness.reachReview()

        harness.model.useDefaults()
        #expect(!harness.model.canCancel)
        harness.model.cancel()
        await harness.wait { harness.model.state.isTerminal }

        #expect(harness.model.state == .completed(harness.model.state.context!, .restoredProductionDefaults))
        #expect(harness.appModel.gestureSettings.calibrationProfile == nil)
        #expect(await harness.store.saveCount() == 1)
    }

    @Test("Gesture settings can reset an applied calibration (CA-6)")
    func settingsResetRemovesProfile() async throws {
        let harness = try CalibrationHarness(existingProfile: true, start: false)
        #expect(
            GestureCalibrationStatus(
                profile: harness.appModel.gestureSettings.calibrationProfile, systemVersion: .current
            ).canReset)

        await harness.appModel.resetGestureCalibrationToDefaults()

        #expect(harness.appModel.gestureSettings.calibrationProfile == nil)
        #expect(!GestureCalibrationStatus(profile: nil, systemVersion: .current).canReset)
        #expect(await harness.store.saveCount() == 1)
    }

    @Test("Profiles store the macOS build and flag a changed system for review (CA-11)")
    func profileTracksProductBuild() async throws {
        let harness = try CalibrationHarness(start: false)
        let candidate = GestureCalibrationCandidate(
            thresholds: GestureRecognitionThresholds(verticalActivationDistance: 0.005),
            quality: .good,
            comparison: .init(productionDefault: CalibrationHarness.summary, candidate: CalibrationHarness.summary),
            acceptedTrialCount: 4,
            completedTrialKinds: [.tap]
        )

        try await harness.appModel.persistGestureCalibration(
            .candidate(candidate),
            systemVersion: .init(majorVersion: 15, build: "24F74")
        )

        let profile = try #require(harness.appModel.gestureSettings.calibrationProfile)
        #expect(profile.operatingSystemBuild == "24F74")
        let same = GestureCalibrationStatus(profile: profile, systemVersion: .init(majorVersion: 15, build: "24F74"))
        let updated = GestureCalibrationStatus(profile: profile, systemVersion: .init(majorVersion: 15, build: "24G84"))
        let unknown = GestureCalibrationStatus(
            profile: profile, systemVersion: .init(majorVersion: 15, build: "unknown"))
        #expect(same.reviewNote == nil)
        #expect(updated.reviewNote?.contains("24G84") == true)
        #expect(unknown.reviewNote == nil)
    }

    @Test("The build accessor reads ProductBuildVersion, not the version string (CA-11)")
    func productBuildVersionAccessor() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let plist = directory.appending(path: "SystemVersion.plist")
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["ProductBuildVersion": "25A1234", "ProductVersion": "26.0"],
            format: .xml,
            options: 0
        )
        try data.write(to: plist)

        #expect(GestureCalibrationSystemVersion.productBuildVersion(at: plist) == "25A1234")
        #expect(
            GestureCalibrationSystemVersion.productBuildVersion(at: directory.appending(path: "missing")) == "unknown")
    }

    @Test("Plans give each enabled axis four sweeps, two diagonals, and the response delay (CA-3, CA-8, CA-10)")
    func plansCarryEnoughEvidence() throws {
        var settings = GestureSettings.default
        settings.volumeAdjustment = .init(isEnabled: true, trigger: .fourFinger)
        settings.interactiveWindowSwitcherEnabled = true
        settings.volumePreferences.responseMilliseconds = 100

        let quick = try GestureCalibrationTrialPlan.plan(for: .quick, settings: settings)
        let full = try GestureCalibrationTrialPlan.plan(for: .full, settings: settings)

        for plan in [quick, full] {
            #expect(plan.count { $0.kind == .verticalSweep } == 4)
            #expect(plan.count { $0.kind == .horizontalSweep } == 4)
            #expect(plan.count { $0.kind == .diagonalRejection } == 2)
            #expect(
                plan.allSatisfy { $0.verticalResponseMilliseconds == settings.volumePreferences.responseMilliseconds })
        }
        #expect(GestureCalibrationTrial.fingerLabel(6) == "6 fingers")
    }
}
