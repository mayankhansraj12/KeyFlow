import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Design system feedback components", .serialized)
struct DesignSystemFeedbackRenderTests {
    private func expectRenders(_ view: some View) {
        for variant in renderVariants {
            let size = renderedFittingSize(of: view, size: variant.size, appearance: variant.appearance)
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
    }

    @Test("Badges and status labels render in every tone")
    func badgesRender() {
        expectRenders(
            VStack {
                ForEach(KFStatusTone.allCases, id: \.self) { tone in
                    StatusBadge("Needs Retest", tone: tone, systemImage: tone.symbol)
                    StatusLabel("Active", tone: tone)
                }
            }
        )
    }

    @Test("Banners render inline and window-wide, with and without actions")
    func bannersRender() {
        expectRenders(
            VStack {
                InlineBanner(tone: .caution, title: "Shortcuts Are Off", message: "Grant Accessibility access.") {
                    Button("Open Permissions") {}
                }
                InlineBanner(tone: .info, title: "KeyFlow is paused.", style: .window)
                InlineBanner(tone: .critical, title: "Configuration needs attention")
            }
        )
    }

    @Test("Headers, tiles, chips, and metrics render")
    func headersAndTilesRender() {
        expectRenders(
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
    }

    @Test("The step indicator renders every position and reads as one spoken step")
    func stepIndicator() {
        let steps = ["Welcome", "Permissions", "Features"]
        for current in steps.indices {
            expectRenders(StepIndicator(steps: steps, current: current))
        }
        #expect(StepIndicator.accessibilityText(steps: steps, current: 1) == "Step 2 of 3, Permissions")
        #expect(StepIndicator.accessibilityText(steps: steps, current: 9).isEmpty)
    }
}
