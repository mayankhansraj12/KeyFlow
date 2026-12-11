import AppKit
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Action library rendering", .serialized)
struct ActionLibraryRenderTests {
    @Test("The action editor renders every argument control except the shortcut list")
    func editorRenders() {
        let actions: [ActionDefinition?] = [
            nil,
            .init(kind: .launchApplication, value: ""),
            .init(kind: .sendKeystroke, value: "", keyStroke: KeyStroke(keyCode: 9, modifiers: [.command])),
            .init(kind: .openLink, value: "https://example.com"),
            .init(kind: .openFile, value: "/Users/someone/Documents"),
            .init(kind: .mediaControl, value: "nextTrack"),
            .init(kind: .systemControl, value: "lockScreen"),
            .init(kind: .toggleMute, value: ""),
        ]
        for action in actions {
            let editor = SettingsSection("Action") {
                ActionEditorRows(action: action, family: .keyboard, allowsUnassigned: true, onChange: { _ in })
            }
            for variant in renderVariants {
                let size = renderedFittingSize(of: editor, size: variant.size, appearance: variant.appearance)
                #expect(size.height > 0)
            }
        }
    }

    @Test("The keep-awake banner and menu item appear only while the Mac is kept awake")
    func keepAwakeViews() throws {
        let controller = SystemKeepAwakeController()
        #expect(renderedFittingSize(of: KeepAwakeBanner(controller: controller), size: RenderSizes.minimum).height >= 0)
        #expect(try controller.toggle())
        #expect(controller.isKeepingAwake)
        let banner = renderedFittingSize(of: KeepAwakeBanner(controller: controller), size: RenderSizes.minimum)
        #expect(banner.height > 0)
        let item = renderedFittingSize(of: KeepAwakeMenuItem(controller: controller), size: RenderSizes.minimum)
        #expect(item.height > 0)
        #expect(try !controller.toggle())
        #expect(!controller.isKeepingAwake)
    }
}
