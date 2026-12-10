import Testing

@testable import KeyFlowApp

@Suite("Overview presentation")
struct OverviewPresentationTests {
    private let active = RuntimeStatusPresentation(
        .init(
            configurationStatus: .ready,
            isPaused: false,
            isRecording: false,
            engineStatus: .running,
            multitouchStatus: .running
        )
    )

    @Test("A healthy setup needs no attention")
    func healthy() {
        let overview = OverviewPresentation(.init(runtime: active))
        #expect(overview.attention.isEmpty)
        #expect(
            overview.features.map(\.section) == [
                .shortcuts, .gestures, .windowSwitcher, .customGestures, .calibration, .updates,
            ])
    }

    @Test("Attention lists every problem once, with the action that fixes it")
    func attentionItems() {
        var inputs = OverviewPresentation.Inputs(runtime: active)
        inputs.accessibilityMissing = true
        inputs.inputMonitoringRequired = true
        inputs.conflictCount = 2
        inputs.needsRetestCount = 1
        inputs.calibrationReviewRecommended = true
        inputs.loginItemNeedsApproval = true
        inputs.dockRelaunchPending = true
        inputs.updateAvailableTitle = "Update Available: KeyFlow 0.4.0…"
        let attention = OverviewPresentation(inputs).attention
        #expect(
            attention.map(\.id) == [
                "accessibility", "conflicts", "retest", "calibration", "loginItem", "dock", "update",
            ])
        #expect(attention.first?.action == .open(.permissions))
        #expect(attention.first { $0.id == "conflicts" }?.title == "2 shortcuts have conflicts")
        #expect(attention.first { $0.id == "retest" }?.action == .openGestureStudio)
        #expect(attention.first { $0.id == "dock" }?.action == .relaunch)
        #expect(Set(attention.map(\.id)).count == attention.count)
    }

    @Test("Input Monitoring is named only when Accessibility is granted")
    func inputMonitoring() {
        var inputs = OverviewPresentation.Inputs(runtime: active)
        inputs.inputMonitoringRequired = true
        #expect(OverviewPresentation(inputs).attention.map(\.id) == ["inputMonitoring"])
    }

    @Test("Feature cards summarize counts in plain language")
    func summaries() {
        var inputs = OverviewPresentation.Inputs(runtime: active)
        inputs.shortcutCount = 3
        inputs.enabledShortcutCount = 2
        inputs.enabledGestureFeatures = ["Volume", "Mute"]
        inputs.windowSwitcherEnabled = true
        inputs.customGestureCount = 4
        inputs.enabledCustomGestureCount = 1
        let cards = Dictionary(uniqueKeysWithValues: OverviewPresentation(inputs).features.map { ($0.section, $0) })
        #expect(cards[.shortcuts]?.summary == "3 shortcuts, 2 on")
        #expect(cards[.gestures]?.summary == "Volume, Mute on")
        #expect(cards[.windowSwitcher]?.summary == "On")
        #expect(cards[.customGestures]?.summary == "1 of 4 running")
        let empty = OverviewPresentation(.init(runtime: active)).features
        #expect(empty.first?.summary == "No shortcuts yet")
        #expect(empty.first { $0.section == .gestures }?.summary == "All off")
        #expect(empty.first { $0.section == .gestures }?.isOn == false)
    }
}
