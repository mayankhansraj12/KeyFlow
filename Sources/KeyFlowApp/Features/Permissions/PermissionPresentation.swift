import Foundation

/// One permission as the Permissions page and onboarding show it.
struct PermissionItem: Identifiable, Equatable {
    enum Kind: String, CaseIterable, Sendable {
        case accessibility
        case screenRecording
        case inputMonitoring
    }

    let kind: Kind
    let title: String
    let purpose: String
    let isOptional: Bool
    let isGranted: Bool

    var id: Kind { kind }
    var badgeText: String { isOptional ? "Optional" : "Required" }
}

enum PermissionPresentation {
    static func items(for status: PermissionStatus) -> [PermissionItem] {
        [
            PermissionItem(
                kind: .accessibility,
                title: "Accessibility",
                purpose: "Runs your keyboard shortcuts and brings the window you choose to the front.",
                isOptional: false,
                // macOS lists event posting under Accessibility too.
                isGranted: status.accessibilityGranted && status.postEventGranted
            ),
            PermissionItem(
                kind: .screenRecording,
                title: "Screen Recording",
                purpose: "Shows live window previews in the Window Switcher, and lets KeyFlow save a screenshot "
                    + "copy when macOS sends screenshots to the Clipboard, Preview, Mail, or Messages.",
                isOptional: true,
                isGranted: status.screenRecordingGranted
            ),
            PermissionItem(
                kind: .inputMonitoring,
                title: "Input Monitoring",
                purpose: "Usually not needed. Grant it only if KeyFlow says macOS is still blocking shortcuts.",
                isOptional: true,
                isGranted: status.inputMonitoringGranted
            ),
        ]
    }

    /// Required permissions that are still missing.
    static func missingRequiredCount(for status: PermissionStatus) -> Int {
        items(for: status).filter { !$0.isOptional && !$0.isGranted }.count
    }

    static func technicalSummary(for status: PermissionStatus) -> String {
        func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }
        return "AX trusted: \(yesNo(status.accessibilityGranted)); event posting: \(yesNo(status.postEventGranted)); "
            + "event listening: \(yesNo(status.inputMonitoringGranted)); "
            + "window previews: \(yesNo(status.screenRecordingGranted))"
    }
}
