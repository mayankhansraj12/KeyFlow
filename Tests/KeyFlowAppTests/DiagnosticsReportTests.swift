import Testing

@testable import KeyFlowApp

@Suite("Diagnostics report")
struct DiagnosticsReportTests {
    @Test("Aggregate calibration state is present but thresholds and mapping data are redacted")
    func calibrationIsRedacted() {
        let report = DiagnosticsReportBuilder.build(
            .init(
                appVersion: "1.0",
                appBuild: "10",
                configurationSchema: 21,
                configurationRevision: 7,
                mappingCount: 4,
                enabledMappingCount: 2,
                keyboardStatus: "running",
                multitouchStatus: "running",
                calibrationAlgorithmVersion: 1,
                calibrationQuality: "good",
                calibrationAcceptedTrialCount: 18,
                normalGestureMetrics: .init(
                    receivedFrames: 500,
                    coalescedFrames: 120,
                    processedFrames: 380,
                    irrelevantFrames: 90,
                    publishedResults: 180,
                    overflowCount: 0,
                    mailboxHighWaterMark: 3
                ),
                accessibilityGranted: true,
                inputMonitoringGranted: true,
                postEventGranted: true,
                screenRecordingGranted: true
            )
        )

        #expect(report.contains("Mappings: 4"))
        #expect(report.contains("Keyboard: running"))
        #expect(report.contains("Calibration: algorithm 1; quality good; accepted trials 18"))
        #expect(report.contains("Gesture frames coalesced: 120"))
        #expect(report.contains("Gesture mailbox high-water mark: 3"))
        #expect(!report.contains("horizontalActivationDistance"))
        #expect(report.contains("raw touch data are intentionally excluded"))
    }
}
