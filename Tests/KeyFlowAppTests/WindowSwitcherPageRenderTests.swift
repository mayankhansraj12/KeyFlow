import AppKit
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Window Switcher page rendering", .serialized)
struct WindowSwitcherPageRenderTests {
    @Test("The page renders with defaults and with customized, edge-to-edge previews")
    func pageStates() async {
        let defaults = await makeRenderModel()
        let customized = await makeRenderModel()
        customized.setInteractiveWindowSwitcherEnabled(true)
        customized.updateWindowSwitcherPreferences {
            $0.previewStyle = .edgeToEdge
            $0.cardSize = .large
            $0.appearance = OverlayAppearanceEditing.applyingBackground(.midnight, to: $0.appearance)
        }
        #expect(customized.windowSwitcherPreferences.appearance.theme == .dark)
        for model in [defaults, customized] {
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: WindowSwitcherSettingsView().environmentObject(model),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.width > 0)
                #expect(size.height > 0)
            }
        }
    }
}
