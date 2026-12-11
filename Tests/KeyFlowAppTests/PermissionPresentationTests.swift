import Testing

@testable import KeyFlowApp

@Suite("Permission presentation")
struct PermissionPresentationTests {
    private func status(
        accessibility: Bool = true,
        inputMonitoring: Bool = true,
        postEvent: Bool = true,
        screenRecording: Bool = true
    ) -> PermissionStatus {
        PermissionStatus(
            accessibilityGranted: accessibility,
            inputMonitoringGranted: inputMonitoring,
            postEventGranted: postEvent,
            screenRecordingGranted: screenRecording
        )
    }

    @Test("Only Accessibility is required; it needs event posting too")
    func requiredPermissions() {
        let items = PermissionPresentation.items(for: status())
        #expect(items.map(\.kind) == [.accessibility, .screenRecording, .inputMonitoring])
        #expect(items.filter { !$0.isOptional }.map(\.kind) == [.accessibility])
        #expect(PermissionPresentation.missingRequiredCount(for: status()) == 0)
        #expect(PermissionPresentation.missingRequiredCount(for: status(postEvent: false)) == 1)
        #expect(PermissionPresentation.missingRequiredCount(for: status(accessibility: false)) == 1)
        #expect(
            PermissionPresentation.missingRequiredCount(for: status(inputMonitoring: false, screenRecording: false))
                == 0)
    }

    @Test("Badges and purposes use plain language")
    func copy() {
        let items = PermissionPresentation.items(for: status(screenRecording: false))
        #expect(items.first?.badgeText == "Required")
        #expect(items.last?.badgeText == "Optional")
        #expect(items.first { $0.kind == .screenRecording }?.isGranted == false)
        #expect(items.allSatisfy { !$0.purpose.isEmpty })
        let summary = PermissionPresentation.technicalSummary(for: status(screenRecording: false))
        #expect(summary.contains("window previews: no"))
        #expect(!summary.contains("thumbnails"))
    }
}
