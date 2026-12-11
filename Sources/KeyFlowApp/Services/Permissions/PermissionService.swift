import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

struct PermissionStatus: Equatable, Sendable {
    var accessibilityGranted: Bool
    var inputMonitoringGranted: Bool
    var postEventGranted: Bool
    var screenRecordingGranted: Bool
}

enum SystemPermission: Equatable, Sendable {
    case accessibility
    case inputMonitoring
    case screenRecording

    /// TCC services behind this permission. Event posting (PostEvent) is listed in
    /// the Accessibility pane too, so resetting Accessibility must reset both.
    var tccServices: [String] {
        switch self {
        case .accessibility: ["Accessibility", "PostEvent"]
        case .inputMonitoring: ["ListenEvent"]
        case .screenRecording: ["ScreenCapture"]
        }
    }

    var settingsAnchor: String {
        switch self {
        case .accessibility: "Privacy_Accessibility"
        case .inputMonitoring: "Privacy_ListenEvent"
        case .screenRecording: "Privacy_ScreenCapture"
        }
    }
}

@MainActor
protocol PermissionServicing: AnyObject {
    func currentStatus() -> PermissionStatus
    func request(_ permission: SystemPermission)
    func resetRegistration(for permission: SystemPermission) async throws
    func openSettings(for permission: SystemPermission)
    func revealApplicationInFinder()
}

@MainActor
protocol PermissionSystemAccessing: AnyObject {
    var bundleIdentifier: String { get }
    var applicationURL: URL { get }
    func accessibilityGranted() -> Bool
    func inputMonitoringGranted() -> Bool
    func postEventGranted() -> Bool
    func screenRecordingGranted() -> Bool
    func requestAccessibility()
    func requestInputMonitoring() -> Bool
    func requestPostEvent() -> Bool
    func requestScreenRecording() -> Bool
    func reset(service: String, bundleIdentifier: String) async -> (status: Int32, error: String)
    func open(_ url: URL) -> Bool
    func revealInFinder(_ url: URL)
}

enum PermissionServiceError: LocalizedError {
    case resetFailed(String)

    var errorDescription: String? {
        switch self {
        case let .resetFailed(message): "Could not reset the permission registration: \(message)"
        }
    }
}

final class SystemPermissionService: PermissionServicing {
    /// A single system prompt or Settings window shown in response to one request.
    private enum Prompt: Hashable {
        case accessibility
        case postEvent
        case inputMonitoring
        case screenRecording
    }

    private let system: any PermissionSystemAccessing
    private var promptedThisSession: Set<Prompt> = []

    init(system: (any PermissionSystemAccessing)? = nil) {
        self.system = system ?? SystemPermissionAccess()
    }

    func currentStatus() -> PermissionStatus {
        PermissionStatus(
            accessibilityGranted: system.accessibilityGranted(),
            inputMonitoringGranted: system.inputMonitoringGranted(),
            postEventGranted: system.postEventGranted(),
            screenRecordingGranted: system.screenRecordingGranted()
        )
    }

    /// Shows at most one piece of system UI per request: the macOS prompt the first
    /// time, then System Settings on a repeated request (macOS shows each prompt only
    /// once). Event posting is requested only after Accessibility is granted because
    /// both prompts point at the same Settings pane.
    func request(_ permission: SystemPermission) {
        switch permission {
        case .accessibility:
            if !system.accessibilityGranted() {
                promptOnce(.accessibility, settings: permission) { system.requestAccessibility() }
            } else if !system.postEventGranted() {
                promptOnce(.postEvent, settings: permission) { _ = system.requestPostEvent() }
            }
        case .inputMonitoring:
            guard !system.inputMonitoringGranted() else { return }
            promptOnce(.inputMonitoring, settings: permission) { _ = system.requestInputMonitoring() }
        case .screenRecording:
            guard !system.screenRecordingGranted() else { return }
            promptOnce(.screenRecording, settings: permission) { _ = system.requestScreenRecording() }
        }
    }

    func resetRegistration(for permission: SystemPermission) async throws {
        for service in permission.tccServices {
            let result = await system.reset(service: service, bundleIdentifier: system.bundleIdentifier)
            guard result.status == 0 else { throw PermissionServiceError.resetFailed(result.error) }
        }
        // A reset registration can be prompted for again.
        switch permission {
        case .accessibility: promptedThisSession.subtract([.accessibility, .postEvent])
        case .inputMonitoring: promptedThisSession.remove(.inputMonitoring)
        case .screenRecording: promptedThisSession.remove(.screenRecording)
        }
    }

    func openSettings(for permission: SystemPermission) {
        let anchoredURL = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?\(permission.settingsAnchor)"
        )
        let privacyURL = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")
        if let anchoredURL, system.open(anchoredURL) { return }
        if let privacyURL { _ = system.open(privacyURL) }
    }

    func revealApplicationInFinder() {
        system.revealInFinder(system.applicationURL)
    }

    private func promptOnce(_ prompt: Prompt, settings permission: SystemPermission, show: () -> Void) {
        if promptedThisSession.insert(prompt).inserted {
            show()
        } else {
            openSettings(for: permission)
        }
    }
}

@MainActor
final class SystemPermissionAccess: PermissionSystemAccessing {
    var bundleIdentifier: String { Bundle.main.bundleIdentifier ?? "app.keyflow.desktop" }
    var applicationURL: URL { Bundle.main.bundleURL }

    func accessibilityGranted() -> Bool { AXIsProcessTrusted() }
    func inputMonitoringGranted() -> Bool { CGPreflightListenEventAccess() }
    func postEventGranted() -> Bool { CGPreflightPostEventAccess() }
    func screenRecordingGranted() -> Bool { CGPreflightScreenCaptureAccess() }
    func requestAccessibility() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
    func requestInputMonitoring() -> Bool { CGRequestListenEventAccess() }
    func requestPostEvent() -> Bool { CGRequestPostEventAccess() }
    func requestScreenRecording() -> Bool { CGRequestScreenCaptureAccess() }

    func reset(service: String, bundleIdentifier: String) async -> (status: Int32, error: String) {
        await Task.detached(priority: .userInitiated) { () -> (Int32, String) in
            let process = Process()
            let errorPipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", service, bundleIdentifier]
            process.standardError = errorPipe
            do {
                try process.run()
                process.waitUntilExit()
                let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
                return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
            } catch {
                return (-1, error.localizedDescription)
            }
        }.value
    }

    func open(_ url: URL) -> Bool { NSWorkspace.shared.open(url) }
    func revealInFinder(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
}
