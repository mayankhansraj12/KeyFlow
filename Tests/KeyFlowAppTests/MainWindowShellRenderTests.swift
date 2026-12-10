import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Main window shell rendering", .serialized)
struct MainWindowShellRenderTests {
    private func shell(model: AppModel, navigator: MainWindowNavigator) -> some View {
        MainWindowView(onboardingState: InMemoryOnboardingState(hasCompleted: true))
            .environmentObject(model)
            .environmentObject(SoftwareUpdateController.unavailable("Tests."))
            .environmentObject(navigator)
            .environmentObject(GestureCalibrationLaunchContext())
            .environmentObject(GestureStudioLaunchContext())
    }

    @Test("Every available page renders inside the shell in light and dark at both sizes")
    func everyPageRenders() async {
        let model = await makeRenderModel()
        let navigator = MainWindowNavigator()
        for section in MainWindowView.availableSections {
            navigator.show(section)
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: shell(model: model, navigator: navigator),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.width > 0, "\(section)")
                #expect(size.height > 0, "\(section)")
            }
        }
        #expect(navigator.selection == MainWindowView.availableSections.last)
    }

    @Test("The shell renders paused and with Accessibility missing")
    func attentionStatesRender() async {
        let paused = await makeRenderModel()
        paused.setPaused(true)
        #expect(paused.runtimeStatus.kind == .paused)
        let missing = await makeRenderModel(
            permissions: ScriptedPermissionService(accessibility: false, postEvent: false)
        )
        for model in [paused, missing] {
            let navigator = MainWindowNavigator()
            navigator.show(.shortcuts)
            let size = renderedFittingSize(of: shell(model: model, navigator: navigator), size: RenderSizes.minimum)
            #expect(size.height > 0)
        }
    }

    @Test("Status footer and banners render on their own")
    func componentsRender() async {
        let model = await makeRenderModel()
        model.setPaused(true)
        for view in [AnyView(RuntimeStatusFooter()), AnyView(PausedBanner()), AnyView(ConfigurationStatusBanner())] {
            let size = renderedFittingSize(of: view.environmentObject(model), size: RenderSizes.minimum)
            #expect(size.width >= 0)
        }
        #expect(model.isPaused)
    }
}
