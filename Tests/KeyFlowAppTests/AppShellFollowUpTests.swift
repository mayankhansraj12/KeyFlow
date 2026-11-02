import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("App shell follow-up regressions")
struct AppShellFollowUpTests {
    @Test("CF-10: permission and login-item state come only from the services the caller injects")
    func systemServicesAreInjected() {
        let permissions = ShellRecordingPermissionService()
        let loginItems = ActionAreaLoginItemService()
        loginItems.status = .requiresApproval
        let model = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: permissions,
            loginItemService: loginItems,
            actionExecutor: ActionAreaActionExecutor(),
            runtime: MockRuntimeController(),
            diagnosticsExporter: ActionAreaDiagnosticsExporter(),
            windowSwitcher: ActionAreaWindowSwitcher(),
            applicationPresentation: ActionAreaApplicationPresentation()
        )

        model.requestScreenRecordingPermission()
        model.revealApplicationInFinder()

        #expect(model.permissionStatus == permissions.status)
        #expect(model.screenRecordingGranted)
        #expect(model.launchAtLoginStatus == .requiresApproval)
        #expect(permissions.requests == [.screenRecording])
        #expect(permissions.revealCount == 1)
    }

    @Test("NF-9: a one-shot volume action is refused by the executor and recorded once, without deferral")
    func oneShotVolumeIsRecordedAsUnsupported() async throws {
        let hardware = ActionAreaAudioHardware(volume: 0.5, isMuted: false)
        let hud = ActionAreaVolumeHUD()
        let executor = ActionExecutor(
            syntheticMarker: 42,
            audioController: SystemAudioController(hardware: hardware),
            mediaKeyController: ActionAreaMediaKeys(),
            volumeHUD: hud,
            screenshots: ScreenshotActionExecutor(
                system: ActionAreaScreenshotSystem(
                    configuration: SystemScreenshotSettings.configuration(location: "/nonexistent-keyflow-tests")
                )
            )
        )
        let model = AppModel(
            repository: InMemoryConfigurationStore(),
            permissionService: ActionAreaPermissionService(),
            loginItemService: ActionAreaLoginItemService(),
            actionExecutor: executor,
            runtime: MockRuntimeController(),
            diagnosticsExporter: ActionAreaDiagnosticsExporter(),
            windowSwitcher: ActionAreaWindowSwitcher(),
            applicationPresentation: ActionAreaApplicationPresentation()
        )
        let mapping = Mapping(
            name: "Volume up",
            trigger: .init(kind: .fourFingerSwipeUp),
            action: .init(kind: .volumeUp, value: "")
        )

        model.testMapping(mapping)

        #expect(await actionAreaWaitUntil { !model.activities.isEmpty })
        let activity = try #require(model.activities.first)
        #expect(model.activities.count == 1)
        #expect(activity.occurrenceCount == 1)
        #expect(activity.outcome == .failed(ActionExecutionError.unsupportedAction(.volumeUp).localizedDescription))
        #expect(hardware.volumeWrites.isEmpty)
        #expect(hud.levels.isEmpty)
    }
}

@MainActor
final class ShellRecordingPermissionService: PermissionServicing {
    let status = PermissionStatus(
        accessibilityGranted: false,
        inputMonitoringGranted: true,
        postEventGranted: false,
        screenRecordingGranted: true
    )
    private(set) var requests: [SystemPermission] = []
    private(set) var revealCount = 0

    func currentStatus() -> PermissionStatus { status }
    func request(_ permission: SystemPermission) { requests.append(permission) }
    func resetRegistration(for _: SystemPermission) async throws {}
    func openSettings(for _: SystemPermission) {}
    func revealApplicationInFinder() { revealCount += 1 }
}
