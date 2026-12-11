import AppKit
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Window Layouts page model", .serialized)
struct WindowLayoutsModelTests {
    @Test("Recording keys creates or updates one shortcut per layout, and removing deletes it")
    func layoutShortcuts() async {
        let model = await makeRenderModel()
        model.setLayoutShortcut(.leftHalf, keyCode: 123, modifiers: [.control, .option])
        model.setLayoutShortcut(.leftHalf, keyCode: 0, modifiers: [.control, .option, .command])
        let rules = model.mappings.filter { $0.action.kind == .windowLayout }
        #expect(rules.count == 1)
        #expect(model.layoutShortcut(for: .leftHalf)?.trigger.keyCode == 0)
        #expect(model.layoutShortcut(for: .leftHalf)?.isEnabled == true)
        model.removeLayoutShortcut(.leftHalf)
        #expect(model.layoutShortcut(for: .leftHalf) == nil)
        model.addRecommendedWindowShortcuts()
        #expect(
            model.mappings.count(where: { $0.action.kind == .windowLayout }) == RecommendedWindowShortcuts.entries.count
        )
        model.setWindowManagement(WindowManagementSettings(gapPoints: 8, repeatBehavior: .none))
        #expect(model.applicationPreferences.windowManagement.gapPoints == 8)
    }
}

/// Render checks run in the serial render pass (see Scripts/test.sh).
@MainActor
@Suite("Window Layouts rendering", .serialized)
struct WindowLayoutsRenderTests {
    @Test("The page, glyphs, and recommended sheet render in every variant")
    func renders() async {
        let model = await makeRenderModel()
        model.setLayoutShortcut(.maximize, keyCode: 36, modifiers: [.control, .option])
        let page = WindowLayoutsView().environmentObject(model)
        let sheet = RecommendedWindowShortcutsSheet(
            outcomes: RecommendedWindowShortcuts.outcomes(for: model.mappings), onAdd: {})
        for variant in renderVariants {
            #expect(renderedFittingSize(of: page, size: variant.size, appearance: variant.appearance).height > 0)
            #expect(renderedFittingSize(of: sheet, size: variant.size, appearance: variant.appearance).height > 0)
        }
        for layout in WindowLayout.allCases {
            #expect(
                renderedFittingSize(
                    of: WindowLayoutGlyph(layout: layout).frame(width: 90, height: 54), size: RenderSizes.minimum
                ).width > 0)
        }
    }
}
