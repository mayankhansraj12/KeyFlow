import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

/// Render checks run in the serial render pass (see Scripts/test.sh).
@MainActor
@Suite("Shortcut list rendering", .serialized)
struct ShortcutListRenderTests {
    private func populatedModel() async -> AppModel {
        let model = await makeRenderModel()
        for (index, command) in [MediaCommand.nextTrack, .previousTrack, .brightnessUp].enumerated() {
            model.addKeyboardMapping()
            guard let id = model.selectedMappingID else { continue }
            model.updateMapping(id: id) {
                $0.action = ActionDefinition(kind: .mediaControl, value: command.rawValue)
                $0.name = command.displayName
                $0.trigger.keyCode = UInt16(index)
                $0.trigger.modifiers = [.control, .option]
                $0.isEnabled = index > 0
            }
        }
        return model
    }

    @Test("The list renders with a search that matches, one that finds nothing, and an open result")
    func searchRenders() async {
        let model = await populatedModel()
        let first = model.mappings.first?.id
        let pages = [
            MappingsView(initialSearchText: "track"),
            MappingsView(initialSearchText: "no such shortcut"),
            MappingsView(initiallyExpandedMappingID: first, initialSearchText: "next"),
        ]
        for page in pages {
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: page.environmentObject(model), size: variant.size, appearance: variant.appearance)
                #expect(size.width > 0)
                #expect(size.height > 0)
            }
        }
    }

    @Test("Finding nothing removes the rows, so the page is shorter than the full list")
    func searchHidesRows() async {
        let model = await populatedModel()
        func height(_ search: String) -> CGFloat {
            renderedFittingSize(
                of: MappingsView(initialSearchText: search).environmentObject(model).fixedSize(
                    horizontal: false, vertical: true),
                size: RenderSizes.minimum
            ).height
        }
        #expect(height("track") < height(""))
        #expect(height("next track") < height("track"))
    }
}
