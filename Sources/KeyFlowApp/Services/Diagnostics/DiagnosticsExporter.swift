import AppKit
import Foundation
import KeyFlowCore

struct DiagnosticsSnapshot: Sendable {
    let appVersion: String
    let appBuild: String
    let configurationSchema: Int
    let configurationRevision: Int
    let mappingCount: Int
    let enabledMappingCount: Int
    let keyboardStatus: String
    let multitouchStatus: String
    let calibrationAlgorithmVersion: Int?
    let calibrationQuality: String?
    let calibrationAcceptedTrialCount: Int?
    let normalGestureMetrics: NormalGestureRecognitionMetrics
    let accessibilityGranted: Bool
    let inputMonitoringGranted: Bool
    let postEventGranted: Bool
    let screenRecordingGranted: Bool
    var configurationState = ConfigurationStateDiagnostics()
    /// Times macOS disabled the keyboard event tap and KeyFlow re-enabled it.
    var keyboardTapResets = 0
}

/// Configuration storage state for support, without any configuration content.
struct ConfigurationStateDiagnostics: Sendable {
    var storedSchema: Int?
    var load = "not loaded"
    var recovery: String?
    var warnings: [String] = []
    var lastSave = "none this session"
    var editing = "ready"
    var unavailableItems = 0
}

@MainActor
protocol DiagnosticsExporting: AnyObject {
    func export(_ snapshot: DiagnosticsSnapshot) throws -> URL?
}

@MainActor
final class SystemDiagnosticsExporter: DiagnosticsExporting {
    func export(_ snapshot: DiagnosticsSnapshot) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export KeyFlow Diagnostics"
        panel.nameFieldStringValue = "KeyFlow-Diagnostics.txt"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        try DiagnosticsReportBuilder.build(snapshot).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

enum DiagnosticsReportBuilder {
    static func build(_ snapshot: DiagnosticsSnapshot) -> String {
        """
        KeyFlow Diagnostics
        Generated: \(ISO8601DateFormatter().string(from: Date()))

        Application
        Version: \(snapshot.appVersion) (\(snapshot.appBuild))
        Bundle identifier: \(Bundle.main.bundleIdentifier ?? "unknown")
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Architecture: \(architecture)

        Configuration
        Supported schema: \(snapshot.configurationSchema)
        Stored schema at load: \(snapshot.configurationState.storedSchema.map(String.init) ?? "none")
        Revision: \(snapshot.configurationRevision)
        Load: \(snapshot.configurationState.load)
        Recovery: \(snapshot.configurationState.recovery ?? "none")
        Storage warnings: \(warnings(snapshot))
        Last save: \(snapshot.configurationState.lastSave)
        Editing: \(snapshot.configurationState.editing)
        Unavailable stored items: \(snapshot.configurationState.unavailableItems)
        Mappings: \(snapshot.mappingCount)
        Enabled mappings: \(snapshot.enabledMappingCount)

        Runtime
        Keyboard: \(snapshot.keyboardStatus)
        Keyboard tap resets this session: \(snapshot.keyboardTapResets)
        Multitouch: \(snapshot.multitouchStatus)
        Calibration: \(calibrationDescription(snapshot))
        Gesture frames received: \(snapshot.normalGestureMetrics.receivedFrames)
        Gesture frames coalesced: \(snapshot.normalGestureMetrics.coalescedFrames)
        Gesture frames processed: \(snapshot.normalGestureMetrics.processedFrames)
        Gesture frames skipped as irrelevant: \(snapshot.normalGestureMetrics.irrelevantFrames)
        Gesture results published: \(snapshot.normalGestureMetrics.publishedResults)
        Gesture mailbox overflows: \(snapshot.normalGestureMetrics.overflowCount)
        Gesture mailbox high-water mark: \(snapshot.normalGestureMetrics.mailboxHighWaterMark)

        Permissions
        Accessibility: \(yesNo(snapshot.accessibilityGranted))
        Input Monitoring: \(yesNo(snapshot.inputMonitoringGranted))
        Event Posting: \(yesNo(snapshot.postEventGranted))
        Screen Recording: \(yesNo(snapshot.screenRecordingGranted))

        Mapping names, triggers, action values, typed text, and raw touch data are intentionally excluded.
        """
    }

    private static var architecture: String {
        #if arch(arm64)
            "arm64"
        #elseif arch(x86_64)
            "x86_64"
        #else
            "unknown"
        #endif
    }

    private static func calibrationDescription(_ snapshot: DiagnosticsSnapshot) -> String {
        guard let algorithm = snapshot.calibrationAlgorithmVersion,
            let quality = snapshot.calibrationQuality,
            let accepted = snapshot.calibrationAcceptedTrialCount
        else { return "production defaults" }
        return "algorithm \(algorithm); quality \(quality); accepted trials \(accepted)"
    }

    private static func warnings(_ snapshot: DiagnosticsSnapshot) -> String {
        snapshot.configurationState.warnings.isEmpty
            ? "none" : snapshot.configurationState.warnings.joined(separator: ", ")
    }

    private static func yesNo(_ value: Bool) -> String { value ? "granted" : "not granted" }
}
