import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Overview rendering", .serialized)
struct OverviewRenderTests {
    private func render(_ model: AppModel) -> NSSize {
        var smallest = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        for variant in renderVariants {
            let size = renderedFittingSize(
                of: OverviewView()
                    .environmentObject(model)
                    .environmentObject(SoftwareUpdateController.unavailable("Tests.")),
                size: variant.size,
                appearance: variant.appearance
            )
            smallest = NSSize(width: min(smallest.width, size.width), height: min(smallest.height, size.height))
        }
        return smallest
    }

    @Test("Overview renders healthy, paused, and with a permission missing")
    func overviewStates() async {
        let healthy = await makeRenderModel()
        healthy.addKeyboardMapping()
        healthy.appendActivity(
            ActivityRecord(
                timestamp: .now, mappingName: "Open Safari", trigger: "⌃⌥S", action: "Launch", outcome: .succeeded)
        )
        let paused = await makeRenderModel()
        paused.setPaused(true)
        let missing = await makeRenderModel(
            permissions: ScriptedPermissionService(accessibility: false, postEvent: false)
        )
        for model in [healthy, paused, missing] {
            let size = render(model)
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
        #expect(paused.runtimeStatus.kind == .paused)
    }
}
