import AppKit
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Shortcuts page rendering", .serialized)
struct ShortcutsPageRenderTests {
    private func expectRenders(_ view: some View, model: AppModel) {
        for variant in renderVariants {
            let size = renderedFittingSize(
                of: view.environmentObject(model),
                size: variant.size,
                appearance: variant.appearance
            )
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
    }

    @Test("The empty page offers to add a first shortcut")
    func emptyRenders() async {
        let model = await makeRenderModel()
        #expect(model.mappings.allSatisfy { $0.trigger.kind != .keyboard })
        expectRenders(MappingsView(), model: model)
    }

    @Test("A list renders collapsed and with one shortcut expanded")
    func listRenders() async {
        let model = await makeRenderModel()
        model.addKeyboardMapping()
        model.addKeyboardMapping()
        let ids = model.mappings.filter { $0.trigger.kind == .keyboard }.map(\.id)
        #expect(ids.count == 2)
        if let first = ids.first {
            model.updateMapping(id: first) {
                $0.trigger.keyCode = 1
                $0.trigger.modifiers = [.control, .option]
                $0.action.value = "com.apple.finder"
            }
        }
        expectRenders(MappingsView(), model: model)
        expectRenders(MappingsView(initiallyExpandedMappingID: ids.first), model: model)
        expectRenders(MappingsView(initiallyExpandedMappingID: ids.last), model: model)
    }

    @Test("Two shortcuts with the same keys render their conflict")
    func conflictRenders() async {
        let model = await makeRenderModel()
        model.addKeyboardMapping()
        model.addKeyboardMapping()
        for mapping in model.mappings where mapping.trigger.kind == .keyboard {
            model.updateMapping(id: mapping.id) {
                $0.trigger.keyCode = 1
                $0.trigger.modifiers = [.command, .option]
                $0.action.value = "com.apple.finder"
                $0.isEnabled = true
            }
        }
        #expect(model.conflictingMappingIDs.count == 2)
        expectRenders(MappingsView(initiallyExpandedMappingID: model.conflictingMappingIDs.first), model: model)
    }
}
