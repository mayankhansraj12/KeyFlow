import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

/// A sample page using every layout component, as a page would.
private struct SamplePage: View {
    @State private var isOn = true
    @State private var speed = 1.25
    @State private var size = "Medium"

    var body: some View {
        SettingsPage("Sample", intro: "Every layout component on one page.") {
            SettingsSection("Behavior", footer: "A footer explains the section.") {
                SettingsToggleRow(title: "Window Switcher", detail: "Swipe sideways.", isOn: $isOn)
                SettingsSliderRow(title: "Speed", value: $speed, range: 0.5...2.5, step: 0.25) {
                    String(format: "%.2f×", $0)
                }
                SettingsPickerRow(title: "Card size", selection: $size) {
                    ForEach(["Small", "Medium", "Large"], id: \.self) { Text($0).tag($0) }
                }
                SettingsPickerRow(title: "Layout", style: .segmented, selection: $size) {
                    ForEach(["Small", "Medium", "Large"], id: \.self) { Text($0).tag($0) }
                }
            }
            SettingsSection("Details") {
                SettingsValueRow(title: "Version", value: "0.3.0 (10)", selectable: true)
                SettingsNavigationRow(title: "Sound Bar", detail: "Customize the indicator.", value: "On") {}
                SettingsRow("A row with a long explanation", detail: String(repeating: "Detail text. ", count: 12))
            } accessory: {
                Button("Restore Defaults") {}
            }
        }
    }
}

@MainActor
@Suite("Design system layout rendering", .serialized)
struct DesignSystemLayoutRenderTests {
    @Test("A page of sections and rows renders in light and dark at both window sizes")
    func pageRendersInAllVariants() {
        for variant in renderVariants {
            let size = renderedFittingSize(of: SamplePage(), size: variant.size, appearance: variant.appearance)
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
    }

    @Test("Rows fall back to a stacked layout in a narrow window without collapsing")
    func narrowLayoutRenders() {
        let narrow = renderedFittingSize(of: SamplePage(), size: NSSize(width: 360, height: 560))
        #expect(narrow.height > 0)
        #expect(narrow.width > 0)
    }

    @Test("A section without a title or accessory still renders its rows")
    func untitledSectionRenders() {
        let size = renderedFittingSize(
            of: SettingsSection { SettingsRow("Only row") },
            size: RenderSizes.minimum
        )
        #expect(size.height >= KFLayout.rowMinHeight)
    }
}
