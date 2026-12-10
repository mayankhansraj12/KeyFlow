import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Permissions and General pages rendering", .serialized)
struct PermissionsAndGeneralRenderTests {
    @Test("Both pages render with permissions granted and missing")
    func pagesRender() async {
        let granted = await makeRenderModel(permissions: ScriptedPermissionService(screenRecording: true))
        let missing = await makeRenderModel(
            permissions: ScriptedPermissionService(accessibility: false, inputMonitoring: false, postEvent: false)
        )
        for model in [granted, missing] {
            for page in [AnyView(PermissionsView()), AnyView(GeneralSettingsView())] {
                for variant in renderVariants {
                    let size = renderedFittingSize(
                        of: page.environmentObject(model),
                        size: variant.size,
                        appearance: variant.appearance
                    )
                    #expect(size.height > 0)
                }
            }
        }
        #expect(PermissionPresentation.missingRequiredCount(for: missing.permissionStatus) == 1)
    }

    @Test("General renders paused and the troubleshooting section renders on its own")
    func generalStates() async {
        let model = await makeRenderModel()
        model.setPaused(true)
        let general = renderedFittingSize(of: GeneralSettingsView().environmentObject(model), size: RenderSizes.minimum)
        let troubleshooting = renderedFittingSize(
            of: PermissionTroubleshootingSection().environmentObject(model),
            size: RenderSizes.minimum
        )
        #expect(general.height > 0)
        #expect(troubleshooting.height > 0)
        #expect(model.isPaused)
    }
}
