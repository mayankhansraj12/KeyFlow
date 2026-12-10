import AppKit
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Gestures page rendering", .serialized)
struct GesturesPageRenderTests {
    private func expectRenders(_ model: AppModel) {
        for variant in renderVariants {
            let size = renderedFittingSize(
                of: GestureSettingsView().environmentObject(model),
                size: variant.size,
                appearance: variant.appearance
            )
            #expect(size.width > 0)
            #expect(size.height > 0)
        }
    }

    @Test("The page renders with defaults and with every feature and copy option on")
    func pageStates() async {
        let defaults = await makeRenderModel()
        expectRenders(defaults)

        let configured = await makeRenderModel()
        configured.setVolumeAdjustmentEnabled(true)
        for feature in GestureFeature.allCases {
            configured.setGestureFeatureEnabled(feature, enabled: true)
        }
        configured.setAdditionalScreenshotCopyEnabled(true)
        #expect(configured.gestureSettings.volumeAdjustment.isEnabled)
        #expect(configured.gestureSettings.screenshotStorage.saveAdditionalCopy)
        expectRenders(configured)
    }

    @Test("Rows render on their own, including a feature whose gesture conflicts")
    func rowsRender() async {
        let model = await makeRenderModel()
        for feature in GestureFeature.allCases {
            let size = renderedFittingSize(
                of: DiscreteGestureRow(feature: feature).environmentObject(model),
                size: RenderSizes.minimum
            )
            #expect(size.height > 0)
        }
        let picker = renderedFittingSize(
            of: GestureTriggerPicker(
                feature: .mute,
                settings: model.gestureSettings,
                selection: .constant(model.discreteSetting(for: .mute).trigger)
            ),
            size: RenderSizes.minimum
        )
        #expect(picker.width > 0)
    }
}
