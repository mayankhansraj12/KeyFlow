import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Design system feedback components", .serialized)
struct DesignSystemFeedbackRenderTests {
    /// Whether `view` lays out with a non-zero size in every render variant.
    private func rendersInEveryVariant(_ view: some View) -> Bool {
        renderVariants.allSatisfy { variant in
            let size = renderedFittingSize(of: view, size: variant.size, appearance: variant.appearance)
            return size.width > 0 && size.height > 0
        }
    }

    @Test("Badges and status labels render in every tone")
    func badgesRender() {
        #expect(
            rendersInEveryVariant(
                VStack {
                    ForEach(KFStatusTone.allCases, id: \.self) { tone in
                        StatusBadge("Needs Retest", tone: tone, systemImage: tone.symbol)
                        StatusLabel("Active", tone: tone)
                    }
                }
            )
        )
    }

    @Test("Banners render inline and window-wide, with and without actions")
    func bannersRender() {
        #expect(
            rendersInEveryVariant(
                VStack {
                    InlineBanner(tone: .caution, title: "Shortcuts Are Off", message: "Grant Accessibility access.") {
                        Button("Open Permissions") {}
                    }
                    InlineBanner(tone: .info, title: "KeyFlow is paused.", style: .window)
                    InlineBanner(tone: .critical, title: "Configuration needs attention")
                }
            )
        )
    }

    @Test("Headers, tiles, chips, and metrics render")
    func headersAndTilesRender() {
        #expect(
            rendersInEveryVariant(
                VStack {
                    FeatureHeader(title: "Volume", detail: "Swipe up or down.", systemImage: "speaker.wave.3.fill")
                    FeatureHeader(
                        title: "Window Switcher",
                        detail: "Swipe sideways.",
                        systemImage: "rectangle.3.group",
                        isOn: .constant(true)
                    )
                    HStack {
                        IconTile(systemImage: "keyboard", size: .small)
                        IconTile(systemImage: "hand.tap", size: .medium, tone: .positive)
                        IconTile(systemImage: "scope", size: .large, tone: .caution)
                    }
                    HStack {
                        KeyChip("⌃⌥S", accessibilityLabel: "Control Option S")
                        KeyChip("", isPlaceholder: true)
                    }
                    MetricTile(value: "18 ms", label: "Response", systemImage: "timer")
                }
            )
        )
    }

    @Test("The step indicator renders every position and reads as one spoken step")
    func stepIndicator() {
        let steps = ["Welcome", "Permissions", "Features"]
        for current in steps.indices {
            #expect(rendersInEveryVariant(StepIndicator(steps: steps, current: current)))
        }
        #expect(StepIndicator.accessibilityText(steps: steps, current: 1) == "Step 2 of 3, Permissions")
        #expect(StepIndicator.accessibilityText(steps: steps, current: 9).isEmpty)
    }
}
