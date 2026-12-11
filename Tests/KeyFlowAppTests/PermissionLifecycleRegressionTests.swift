import Foundation
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Permission and login-item regressions")
struct PermissionLifecycleRegressionTests {
    @Test("KB-9: resetting Accessibility also resets event posting, which shares its pane")
    func accessibilityResetCoversPostEvent() async throws {
        let system = RecordingPermissionSystem()
        let service = SystemPermissionService(system: system)

        try await service.resetRegistration(for: .accessibility)
        try await service.resetRegistration(for: .inputMonitoring)

        #expect(system.resets.map(\.service) == ["Accessibility", "PostEvent", "ListenEvent"])
        #expect(system.resets.allSatisfy { $0.bundleIdentifier == "app.keyflow.tests" })
    }

    @Test("KB-9: a request shows one piece of system UI: the prompt first, then System Settings")
    func requestsAreSequenced() {
        let system = RecordingPermissionSystem()
        let service = SystemPermissionService(system: system)

        service.request(.accessibility)
        #expect(system.events == ["prompt:Accessibility"])

        service.request(.accessibility)
        #expect(system.events == ["prompt:Accessibility", "settings:Privacy_Accessibility"])

        system.accessibility = true
        service.request(.accessibility)
        service.request(.accessibility)
        #expect(system.events.suffix(2) == ["prompt:PostEvent", "settings:Privacy_Accessibility"])

        system.events.removeAll()
        service.request(.inputMonitoring)
        service.request(.screenRecording)
        service.request(.inputMonitoring)
        #expect(system.events == ["prompt:ListenEvent", "prompt:ScreenCapture", "settings:Privacy_ListenEvent"])

        system.events.removeAll()
        system.postEvent = true
        system.inputMonitoring = true
        service.request(.accessibility)
        service.request(.inputMonitoring)
        #expect(system.events.isEmpty)
    }

    @Test("KB-9: a reset registration can be prompted for again")
    func resetAllowsANewPrompt() async throws {
        let system = RecordingPermissionSystem()
        let service = SystemPermissionService(system: system)
        service.request(.screenRecording)

        try await service.resetRegistration(for: .screenRecording)
        service.request(.screenRecording)

        #expect(system.events == ["prompt:ScreenCapture", "prompt:ScreenCapture"])
    }

    @Test("KB-9: a tap failure blames Input Monitoring only when Accessibility checks pass")
    func tapFailureDiagnosis() {
        #expect(
            EventTapFailureDiagnosis.status(
                accessibilityTrusted: false, postEventGranted: true, listenEventGranted: false)
                == .permissionRequired("Accessibility")
        )
        #expect(
            EventTapFailureDiagnosis.status(
                accessibilityTrusted: true, postEventGranted: false, listenEventGranted: false)
                == .permissionRequired("Accessibility")
        )
        #expect(
            EventTapFailureDiagnosis.status(
                accessibilityTrusted: true, postEventGranted: true, listenEventGranted: false)
                == .permissionRequired("Input Monitoring")
        )
        guard
            case .failed = EventTapFailureDiagnosis.status(
                accessibilityTrusted: true,
                postEventGranted: true,
                listenEventGranted: true
            )
        else {
            Issue.record("A tap refused with every grant in place must be reported as a failure")
            return
        }
    }

    @Test("KB-11: a login item awaiting approval is shown as requested, with a route to System Settings")
    func loginItemRequiringApproval() {
        let registration = ApprovalLoginItemRegistration()
        registration.status = .requiresApproval
        let service = SystemLoginItemService(registration: registration)
        let loginItems = ActionAreaLoginItemService()
        loginItems.status = .requiresApproval
        let model = ActionAreaModelHarness(loginItems: loginItems).model

        #expect(service.status == .requiresApproval)
        #expect(!service.isEnabled)
        service.openLoginItemsSettings()
        #expect(registration.openSettingsCount == 1)

        #expect(model.launchAtLoginStatus == .requiresApproval)
        #expect(model.launchAtLoginEnabled)
        model.openLoginItemsSettings()
        #expect(loginItems.openSettingsCount == 1)
    }

    @Test("KB-11: approval in System Settings is picked up on refresh, and a denial is not an error")
    func loginItemStatusRefreshes() {
        let loginItems = ActionAreaLoginItemService()
        let model = ActionAreaModelHarness(loginItems: loginItems).model

        loginItems.statusAfterSet = .requiresApproval
        loginItems.setError = ActionAreaTestError.refused
        model.setLaunchAtLogin(true)
        #expect(model.launchAtLoginStatus == .requiresApproval)
        #expect(model.errorMessage == nil)

        loginItems.status = .enabled
        model.refreshLaunchAtLoginStatus()
        #expect(model.launchAtLoginStatus == .enabled)

        loginItems.statusAfterSet = .enabled
        model.setLaunchAtLogin(false)
        #expect(model.errorMessage?.contains("launch-at-login") == true)
    }
}

@MainActor
private final class RecordingPermissionSystem: PermissionSystemAccessing {
    let bundleIdentifier = "app.keyflow.tests"
    let applicationURL = URL(fileURLWithPath: "/Applications/KeyFlow.app")
    var accessibility = false
    var inputMonitoring = false
    var postEvent = false
    var screenRecording = false
    var events: [String] = []
    var resets: [(service: String, bundleIdentifier: String)] = []

    func accessibilityGranted() -> Bool { accessibility }
    func inputMonitoringGranted() -> Bool { inputMonitoring }
    func postEventGranted() -> Bool { postEvent }
    func screenRecordingGranted() -> Bool { screenRecording }
    func requestAccessibility() { events.append("prompt:Accessibility") }
    func requestInputMonitoring() -> Bool {
        events.append("prompt:ListenEvent")
        return false
    }
    func requestPostEvent() -> Bool {
        events.append("prompt:PostEvent")
        return false
    }
    func requestScreenRecording() -> Bool {
        events.append("prompt:ScreenCapture")
        return false
    }
    func reset(service: String, bundleIdentifier: String) async -> (status: Int32, error: String) {
        resets.append((service, bundleIdentifier))
        return (0, "")
    }
    func open(_ url: URL) -> Bool {
        events.append("settings:\(url.absoluteString.components(separatedBy: "?").last ?? "")")
        return true
    }
    func revealInFinder(_: URL) {}
}

@MainActor
private final class ApprovalLoginItemRegistration: LoginItemRegistration {
    var status: LoginItemStatus = .disabled
    var openSettingsCount = 0
    var isEnabled: Bool { status == .enabled }

    func register() throws { status = .enabled }
    func unregister() throws { status = .disabled }
    func openSystemSettings() { openSettingsCount += 1 }
}
