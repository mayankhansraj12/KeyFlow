import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Multitouch provider lifecycle", .serialized)
@MainActor
struct MultitouchProviderRegressionTests {
    @Test("Launch applies the published capture policy before the native start")
    func launchAppliesCapturePolicyBeforeStart() throws {
        let factory = FakeProviderFactory()
        let monitor = GestureMonitor(makeProvider: factory.make)
        var statuses: [MultitouchProviderStatus] = []
        monitor.onProviderStatus = { statuses.append($0) }

        // AppModel publishes the snapshot before the runtime starts the provider.
        monitor.updateCustomGestureSnapshot(try twoFingerHoldSnapshot())
        monitor.start()

        let provider = try #require(factory.providers.first)
        #expect(provider.startCount == 1)
        #expect(provider.policyAtStart?.movementContactCounts == [2, 3, 4, 5])
        #expect(provider.policyAtStart?.stationaryContactCounts == [2])
        #expect(statuses == [.starting, .running])
    }

    @Test("A missing trackpad is unavailable and is retried until it appears")
    func missingTrackpadIsRetried() throws {
        let factory = FakeProviderFactory()
        factory.configure = { provider in
            provider.startResult = false
            provider.lastStartIssue = .defaultDeviceUnavailable
        }
        let monitor = GestureMonitor(makeProvider: factory.make)
        var statuses: [MultitouchProviderStatus] = []
        monitor.onProviderStatus = { statuses.append($0) }
        monitor.updateCustomGestureSnapshot(try twoFingerHoldSnapshot())

        monitor.start()
        #expect(statuses == [.starting, .unavailable(.defaultDeviceUnavailable)])

        // Unchanged failures do not republish a status on every retry.
        monitor.provider.recoverIfNeeded()
        #expect(factory.providers.count == 2)
        #expect(statuses.count == 2)

        factory.configure = { _ in }
        monitor.provider.recoverIfNeeded()
        let recovered = try #require(factory.providers.last)
        #expect(factory.providers.count == 3)
        #expect(recovered.policyAtStart?.stationaryContactCounts == [2])
        #expect(statuses.last == .running)
    }

    @Test("Launch-wide provider failures are never retried or restarted")
    func permanentFailuresAreNotRetried() {
        for issue in [
            MultitouchProviderIssue.unvalidatedOperatingSystem(majorVersion: 28),
            .disabledByCompatibilityPolicy("blocked"),
            .requiredSymbolsUnavailable,
        ] {
            let factory = FakeProviderFactory()
            factory.configure = { $0.availabilityIssue = issue }
            let monitor = GestureMonitor(makeProvider: factory.make)
            var statuses: [MultitouchProviderStatus] = []
            monitor.onProviderStatus = { statuses.append($0) }

            monitor.start()
            monitor.provider.recoverIfNeeded()
            monitor.provider.restart()

            #expect(factory.providers.count == 1)
            #expect(factory.providers.first?.startCount == 0)
            #expect(statuses == [.starting, .unavailable(issue)])
            #expect(!monitor.provider.isRestartable)
        }
    }

    @Test("Pausing disarms native capture and resuming restores the exact policy")
    func pauseDisarmsCapture() throws {
        let factory = FakeProviderFactory()
        let monitor = GestureMonitor(makeProvider: factory.make)
        monitor.updateCustomGestureSnapshot(try twoFingerHoldSnapshot())
        monitor.start()
        let provider = try #require(factory.providers.first)

        monitor.setPaused(true)
        #expect(provider.appliedPolicies.last == .suspended)
        #expect(provider.appliedPolicies.last?.movementContactCounts.isEmpty == true)

        // Policy changes while paused are remembered, not applied.
        monitor.updateCustomGestureSnapshot(.empty)
        #expect(provider.appliedPolicies.last == .suspended)

        monitor.setPaused(false)
        #expect(provider.appliedPolicies.last == .normal())

        // A provider started while paused starts disarmed.
        monitor.setPaused(true)
        monitor.provider.restart()
        #expect(factory.providers.last?.policyAtStart == .suspended)
    }

    @Test("Wake restarts a healthy provider without republishing its status")
    func wakeRestartIsInvisibleWhenHealthy() throws {
        let factory = FakeProviderFactory()
        let monitor = GestureMonitor(makeProvider: factory.make)
        var statuses: [MultitouchProviderStatus] = []
        monitor.onProviderStatus = { statuses.append($0) }
        monitor.start()
        monitor.provider.updateCapturePolicy(.inspection)

        monitor.provider.restart()

        let first = try #require(factory.providers.first)
        let second = try #require(factory.providers.last)
        #expect(factory.providers.count == 2)
        #expect(first.stopCount == 1)
        #expect(second.startCount == 1)
        #expect(second.policyAtStart == .inspection)
        #expect(statuses == [.starting, .running])
    }

    @Test("A suspended provider stays released through recovery until wake restarts it")
    func suspendedProviderWaitsForWake() throws {
        let factory = FakeProviderFactory()
        let monitor = GestureMonitor(makeProvider: factory.make)
        monitor.start()
        let first = try #require(factory.providers.first)

        monitor.provider.suspend()
        monitor.provider.recoverIfNeeded()
        #expect(first.stopCount == 1)
        #expect(factory.providers.count == 1)
        #expect(!monitor.provider.isRunning)

        monitor.provider.restart()
        #expect(factory.providers.count == 2)
        #expect(monitor.provider.isRunning)

        // An explicit stop is final: wake does not bring the provider back.
        monitor.stop()
        monitor.provider.restart()
        #expect(factory.providers.count == 2)
    }

    @Test("A device that stopped running is replaced and its switcher lifecycle cancelled")
    func deadDeviceIsReplaced() throws {
        let factory = FakeProviderFactory()
        let monitor = GestureMonitor(makeProvider: factory.make)
        var horizontal: [GestureRecognitionEvent] = []
        monitor.onHorizontalGesture = { horizontal.append($0) }
        monitor.start()
        beginHorizontalSwipe(on: monitor)
        #expect(horizontal.count == 1)

        let first = try #require(factory.providers.first)
        monitor.provider.recoverIfNeeded()
        #expect(factory.providers.count == 1)

        first.isDeviceRunning = false
        monitor.provider.recoverIfNeeded()

        #expect(first.stopCount == 1)
        #expect(factory.providers.count == 2)
        #expect(horizontal.last == .horizontalCancelled)
    }

    @Test("Implausible frames disable the provider, cancel the lifecycle and fail closed")
    func implausibleFramesFailClosed() async throws {
        let factory = FakeProviderFactory()
        let monitor = GestureMonitor(makeProvider: factory.make)
        var statuses: [MultitouchProviderStatus] = []
        var horizontal: [GestureRecognitionEvent] = []
        monitor.onProviderStatus = { statuses.append($0) }
        monitor.onHorizontalGesture = { horizontal.append($0) }
        monitor.start()
        beginHorizontalSwipe(on: monitor)
        let provider = try #require(factory.providers.first)

        provider.onFault(.implausibleFrames)
        await waitUntil { statuses.last == .unavailable(.implausibleFrames) }

        #expect(provider.stopCount == 1)
        #expect(horizontal.last == .horizontalCancelled)
        monitor.provider.recoverIfNeeded()
        monitor.provider.restart()
        #expect(factory.providers.count == 1)
    }

    @Test("A fault from a replaced provider is ignored")
    func staleFaultIsIgnored() async throws {
        let factory = FakeProviderFactory()
        let monitor = GestureMonitor(makeProvider: factory.make)
        var statuses: [MultitouchProviderStatus] = []
        monitor.onProviderStatus = { statuses.append($0) }
        monitor.start()
        let replaced = try #require(factory.providers.first)
        monitor.provider.restart()

        replaced.onFault(.implausibleFrames)
        try await Task.sleep(for: .milliseconds(50))

        #expect(statuses == [.starting, .running])
        #expect(monitor.provider.isRunning)
    }

    @Test("The trackpad aspect ratio is exposed for aspect-aware geometry")
    func surfaceAspectRatioIsExposed() {
        let factory = FakeProviderFactory()
        factory.configure = { $0.surfaceAspectRatio = 1.6 }
        let monitor = GestureMonitor(makeProvider: factory.make)
        var reported: [Double?] = []
        monitor.provider.onSurfaceAspectRatioChanged = { reported.append($0) }
        #expect(monitor.provider.surfaceAspectRatio == nil)

        monitor.start()
        #expect(monitor.provider.surfaceAspectRatio == 1.6)
        monitor.provider.restart()
        factory.configure = { $0.surfaceAspectRatio = 1.4 }
        monitor.provider.restart()
        #expect(reported == [1.6, 1.4])
    }

    @Test("Studio inspection captures stationary frames like runtime Hold capture")
    func inspectionCapturesStationaryFrames() {
        #expect(RawMultitouchCapturePolicy.inspection.stationaryContactCounts == [1, 2, 3, 4, 5])
        #expect(RawMultitouchCapturePolicy.inspection.movementContactCounts == [1, 2, 3, 4, 5])
        #expect(RawMultitouchCapturePolicy.suspended.movementContactCounts.isEmpty)
        #expect(RawMultitouchCapturePolicy.suspended.stationaryContactCounts.isEmpty)
    }

    @Test("Newer macOS majors disable the raw provider unless the user opts in")
    func maximumValidatedOperatingSystem() {
        func context(major: Int, optIn: Bool = false) -> MultitouchCompatibilityContext {
            MultitouchCompatibilityContext(
                operatingSystemVersion: .init(majorVersion: major, minorVersion: 0, patchVersion: 0),
                operatingSystemBuild: "27A100",
                forceDisabled: false,
                allowsUnvalidatedOperatingSystem: optIn
            )
        }
        #expect(MultitouchCompatibilityPolicy.maximumValidatedMajorVersion == 27)
        #expect(MultitouchCompatibilityPolicy.evaluate(context(major: 27)) == .allowed)
        #expect(
            MultitouchCompatibilityPolicy.evaluate(context(major: 28))
                == .unvalidatedOperatingSystem(majorVersion: 28)
        )
        #expect(MultitouchCompatibilityPolicy.evaluate(context(major: 28, optIn: true)) == .allowed)
        // Opting in never overrides an explicit build block.
        #expect(
            MultitouchCompatibilityPolicy.evaluate(context(major: 28, optIn: true), blockedBuildPrefixes: ["27A"])
                == .disabled("macOS build 27A100 is blocked")
        )
        #expect(MultitouchProviderIssue.defaultDeviceUnavailable.isRecoverable)
        #expect(MultitouchProviderIssue.startFailed.isRecoverable)
        #expect(!MultitouchProviderIssue.implausibleFrames.isRecoverable)
        #expect(!MultitouchProviderIssue.unvalidatedOperatingSystem(majorVersion: 28).isRecoverable)
    }

    private func twoFingerHoldSnapshot() throws -> CompiledGestureSnapshot {
        let hold = try CompiledGesture(
            displayName: "Hold",
            fingerCountRange: 2...2,
            primitive: .hold(minimumDuration: 0.5, maximumMovement: 0.03, maximumDuration: 1)
        )
        return try CompiledGestureSnapshot(generation: 1, gestures: [hold])
    }

    private func beginHorizontalSwipe(on monitor: GestureMonitor) {
        monitor.receive(fourFingerFrame(x: 0.2, timestamp: 1))
        monitor.receive(fourFingerFrame(x: 0.3, timestamp: 1.1))
    }

    private func fourFingerFrame(x: CGFloat, timestamp: TimeInterval) -> RawTouchFrame {
        RawTouchFrame(
            points: (0..<4).map {
                RawTouchPoint(identifier: Int32($0), state: 4, x: x + CGFloat($0) * 0.1, y: 0.4, size: 1)
            },
            timestamp: timestamp
        )
    }

    /// Returns as soon as `condition` holds; the ceiling only matters on a loaded machine.
    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Condition was not satisfied before the test deadline")
    }
}

final class FakeMultitouchProvider: MultitouchProviding, @unchecked Sendable {
    var availabilityIssue: MultitouchProviderIssue?
    var lastStartIssue: MultitouchProviderIssue?
    var isDeviceRunning = true
    var surfaceAspectRatio: Double?
    var startResult = true
    private(set) var appliedPolicies: [RawMultitouchCapturePolicy] = []
    private(set) var policyAtStart: RawMultitouchCapturePolicy?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    let onFault: @Sendable (MultitouchProviderIssue) -> Void

    init(onFault: @escaping @Sendable (MultitouchProviderIssue) -> Void) {
        self.onFault = onFault
    }

    func start() -> Bool {
        startCount += 1
        policyAtStart = appliedPolicies.last
        return startResult
    }

    func stop() { stopCount += 1 }

    func updateCapturePolicy(_ policy: RawMultitouchCapturePolicy) {
        appliedPolicies.append(policy)
    }
}

@MainActor
final class FakeProviderFactory {
    var configure: (FakeMultitouchProvider) -> Void = { _ in }
    private(set) var providers: [FakeMultitouchProvider] = []

    var make: MultitouchProviderFactory {
        { [self] _, onFault in
            let provider = FakeMultitouchProvider(onFault: onFault)
            configure(provider)
            providers.append(provider)
            return provider
        }
    }
}
