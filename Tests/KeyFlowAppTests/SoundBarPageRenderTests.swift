import AppKit
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Sound Bar page rendering", .serialized)
struct SoundBarPageRenderTests {
    @Test("The page renders with a custom color and every percentage alignment")
    func pageStates() async {
        let model = await makeRenderModel()
        model.updateVolumeHUDAppearance { $0.customAccentColor = PersistedRGBAColor(red: 0.9, green: 0.3, blue: 0.4) }
        for alignment in SoundBarPercentageAlignment.allCases {
            model.setVolumeHUDPercentageAlignment(alignment)
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: SoundBarSettingsView().environmentObject(model),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.width > 0)
            }
        }
        #expect(model.gestureSettings.volumePreferences.hudAppearance.customAccentColor != nil)
    }

    @Test("The custom color sheet renders for light and dark Sound Bars")
    func customColorSheetRenders() {
        for appearance in [NSAppearance(named: .aqua), NSAppearance(named: .darkAqua)].compactMap({ $0 }) {
            let size = renderedFittingSize(
                of: HueColorPickerSheet(initialColor: .systemPink, appearance: appearance) { _ in },
                size: RenderSizes.minimum
            )
            #expect(size.height > 0)
        }
    }
}
