import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Gesture Studio components", .serialized)
struct StudioComponentsRenderTests {
    @Test("Studio pages, workspaces, and status labels render wide, narrow, light, and dark")
    func componentsRender() {
        let page = StudioPage(
            "Live Touch",
            subtitle: "See how KeyFlow reads a gesture.",
            status: { TouchInputStatusLabel(isListening: true, detail: "4 fingers") },
            content: {
                StudioWorkspace {
                    Text("Canvas").frame(height: 200).kfCard()
                } panel: {
                    SettingsSection("Measurements") { SettingsValueRow(title: "Fingers", value: "4") }
                }
                StudioPrivacyFootnote()
            }
        )
        for variant in renderVariants {
            let size = renderedFittingSize(of: page, size: variant.size, appearance: variant.appearance)
            #expect(size.height > 0)
        }
        let narrow = renderedFittingSize(of: page, size: NSSize(width: 520, height: 560))
        #expect(narrow.width > 0)
        let idle = renderedFittingSize(of: TouchInputStatusLabel(isListening: false), size: RenderSizes.minimum)
        #expect(idle.height > 0)
    }
}
