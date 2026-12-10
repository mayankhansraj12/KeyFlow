import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Input recovery without the main window", .serialized)
@MainActor
struct InputRecoveryTests {
    @Test("Keyboard recovery restarts on revocation and waits for a permission change")
    func keyboardRecoveryDecision() {
        let granted = PermissionStatus(
            accessibilityGranted: true,
            inputMonitoringGranted: true,
            postEventGranted: true,
            screenRecordingGranted: false
        )
        var revoked = granted
        revoked.inputMonitoringGranted = false
        let missing = PermissionStatus(
            accessibilityGranted: false,
            inputMonitoringGranted: false,
            postEventGranted: false,
            screenRecordingGranted: false
        )
        let waiting = KeyboardEngineStatus.permissionRequired("Accessibility/Event Control")

        #expect(
            KeyboardTapRecovery.after(permissionChangeFrom: granted, to: revoked, engineStatus: .running)
                == .restart
        )
        #expect(KeyboardTapRecovery.after(permissionChangeFrom: missing, to: missing, engineStatus: waiting) == .none)
        #expect(
            KeyboardTapRecovery.after(permissionChangeFrom: missing, to: granted, engineStatus: waiting)
                == .startIfStopped
        )
        #expect(
            KeyboardTapRecovery.after(permissionChangeFrom: granted, to: granted, engineStatus: .failed("tap"))
                == .startIfStopped
        )
        #expect(
            KeyboardTapRecovery.after(permissionChangeFrom: granted, to: granted, engineStatus: .running)
                == .startIfStopped
        )
    }

    @Test("A permission granted in System Settings starts the tap with no window open")
    func grantRecoversWithoutWindow() async {
        let harness = RecoveryHarness()
        await harness.model.startIfNeeded()
        harness.runtime.onKeyboardStatus?(.permissionRequired("Accessibility/Event Control"))
        #expect(harness.model.inputRecoveryIsUrgent)

        await waitUntil { harness.runtime.inputRecoveries.count >= 2 }
        #expect(harness.runtime.inputRecoveries.allSatisfy { $0 == .none })

        harness.permissions.status.accessibilityGranted = true
        harness.permissions.status.postEventGranted = true
        await waitUntil { harness.runtime.inputRecoveries.contains(.startIfStopped) }
        #expect(harness.model.accessibilityGranted)
        #expect(harness.observer.startCount == 1)
    }

    @Test("Revoking a permission while running recreates the tap")
    func revocationRestartsTap() async {
        let harness = RecoveryHarness(granted: true)
        await harness.model.startIfNeeded()
        harness.runtime.onKeyboardStatus?(.running)
        #expect(!harness.model.inputRecoveryIsUrgent)

        harness.permissions.status.accessibilityGranted = false
        await waitUntil { harness.runtime.inputRecoveries.contains(.restart) }
        #expect(!harness.model.accessibilityGranted)
    }

    @Test("Sleep suspends input at once; wake and device bursts restart multitouch once")
    func lifecycleEventsDriveRuntime() async {
        let harness = RecoveryHarness(granted: true, healthCheckInterval: .seconds(60))
        await harness.model.startIfNeeded()
        harness.runtime.onKeyboardStatus?(.running)

        harness.observer.send(.willSleep)
        #expect(harness.runtime.sleepSuspensionCount == 1)

        harness.observer.send(.didWake)
        harness.observer.send(.didWake)
        harness.observer.send(.trackpadChanged)
        await waitUntil { harness.runtime.multitouchRestartCount == 1 }
        try? await Task.sleep(for: .milliseconds(60))
        #expect(harness.runtime.multitouchRestartCount == 1)

        // Sleep cancels a restart that has not fired yet.
        harness.observer.send(.didWake)
        harness.observer.send(.willSleep)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(harness.runtime.multitouchRestartCount == 1)
        #expect(harness.runtime.sleepSuspensionCount == 2)

        let recoveries = harness.runtime.inputRecoveries.count
        harness.observer.send(.applicationActivated)
        #expect(harness.runtime.inputRecoveries.count == recoveries + 1)

        harness.model.inputRecovery.stop()
        #expect(harness.observer.stopCount == 1)
        #expect(!harness.model.inputRecovery.isRunning)
    }

    @Test("Explicit permission refreshes before launch never start the runtime")
    func refreshBeforeLaunchIsInert() {
        let harness = RecoveryHarness()
        harness.model.refreshPermissions()
        #expect(harness.runtime.inputRecoveries.isEmpty)
        #expect(harness.runtime.startCount == 0)
    }

    @Test("System sleep closes an open window switcher and ends its lifecycle")
    func sleepClosesWindowSwitcher() {
        let runtime = AppRuntimeController(syntheticMarker: 4_242)
        let settings = GestureSettings(interactiveWindowSwitcherEnabled: true)
        runtime.update(snapshot: RuntimeSnapshot(configuration: .init(gestureSettings: settings)))
        var events: [GestureRecognitionEvent] = []
        runtime.onInteractiveWindowSwitcher = { _, event in events.append(event) }

        runtime.receiveHorizontalGesture(.horizontalBegan(translationX: 0.06, translationY: 0))
        runtime.suspendInputForSystemSleep()
        runtime.receiveHorizontalGesture(.horizontalEnded(translationX: 0.12, translationY: 0))

        #expect(events == [.horizontalBegan(translationX: 0.06, translationY: 0), .horizontalCancelled])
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

@MainActor
private final class RecoveryHarness {
    let runtime = MockRuntimeController()
    let permissions = RecoveryPermissionService()
    let observer = FakeSystemInputLifecycleObserver()
    let model: AppModel

    init(granted: Bool = false, healthCheckInterval: Duration = .milliseconds(10)) {
        permissions.status = PermissionStatus(
            accessibilityGranted: granted,
            inputMonitoringGranted: granted,
            postEventGranted: granted,
            screenRecordingGranted: false
        )
        let coordinator = InputRecoveryCoordinator(
            observer: observer,
            timing: .init(
                urgentInterval: .milliseconds(10),
                healthCheckInterval: healthCheckInterval,
                restartDelay: .milliseconds(20)
            )
        )
        model = AppModel(
            repository: RecoveryConfigurationStore(),
            permissionService: permissions,
            loginItemService: RecoveryLoginItemService(),
            runtime: runtime,
            applicationPresentation: RecoveryPresentationController(),
            inputRecovery: coordinator,
            syntheticMarker: 4_241
        )
    }
}

@MainActor
private final class FakeSystemInputLifecycleObserver: SystemInputLifecycleObserving {
    var onEvent: ((SystemInputLifecycleEvent) -> Void)?
    private(set) var startCount = 0
    private(set) var stopCount = 0

    func start() { startCount += 1 }
    func stop() { stopCount += 1 }
    func send(_ event: SystemInputLifecycleEvent) { onEvent?(event) }
}

@MainActor
private final class RecoveryPermissionService: PermissionServicing {
    var status = PermissionStatus(
        accessibilityGranted: false,
        inputMonitoringGranted: false,
        postEventGranted: false,
        screenRecordingGranted: false
    )

    func currentStatus() -> PermissionStatus { status }
    func request(_: SystemPermission) {}
    func resetRegistration(for _: SystemPermission) async throws {}
    func openSettings(for _: SystemPermission) {}
    func revealApplicationInFinder() {}
}

@MainActor
private final class RecoveryLoginItemService: LoginItemServicing {
    var isEnabled = false
    func setEnabled(_ enabled: Bool) throws { isEnabled = enabled }
}

@MainActor
private final class RecoveryPresentationController: ApplicationPresentationControlling {
    var isHiddenFromDock = false
    func prepareHiddenFromDock(_: Bool) {}
    func relaunch() throws {}
}

private actor RecoveryConfigurationStore: ConfigurationStoring {
    func load() async throws -> KeyFlowConfiguration { KeyFlowConfiguration() }
    func save(_: KeyFlowConfiguration) async throws {}
}
