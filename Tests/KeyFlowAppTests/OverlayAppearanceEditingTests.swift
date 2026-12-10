import AppKit
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@Suite("Overlay appearance editing")
struct OverlayAppearanceEditingTests {
    @Test("Light, graphite, and midnight backgrounds choose a readable theme")
    func backgroundsChooseTheme() {
        var appearance = OverlayAppearancePreferences.default
        appearance.theme = .dark
        #expect(OverlayAppearanceEditing.applyingBackground(.light, to: appearance).theme == .light)
        appearance.theme = .light
        #expect(OverlayAppearanceEditing.applyingBackground(.graphite, to: appearance).theme == .dark)
        #expect(OverlayAppearanceEditing.applyingBackground(.midnight, to: appearance).theme == .dark)
        for background in OverlayBackgroundColor.allCases where ![.light, .graphite, .midnight].contains(background) {
            let updated = OverlayAppearanceEditing.applyingBackground(background, to: appearance)
            #expect(updated.theme == appearance.theme)
            #expect(updated.backgroundColor == background)
        }
    }

    @Test("A preset accent replaces a custom color")
    func accentClearsCustomColor() {
        var appearance = OverlayAppearancePreferences.default
        appearance.customAccentColor = PersistedRGBAColor(red: 0.2, green: 0.4, blue: 0.6)
        let accent = WindowSwitcherAccent.allCases.last ?? .blue
        let updated = OverlayAppearanceEditing.applyingAccent(accent, to: appearance)
        #expect(updated.accent == accent)
        #expect(updated.customAccentColor == nil)
    }

    @Test("Values read as whole percentages and points within the editor's ranges")
    func labels() {
        #expect(OverlayAppearanceEditing.opacityLabel(0.85) == "85%")
        #expect(OverlayAppearanceEditing.cornerRadiusLabel(24.4) == "24 pt")
        #expect(OverlayAppearanceEditing.opacityRange.contains(OverlayAppearancePreferences.default.backgroundOpacity))
        #expect(
            OverlayAppearanceEditing.cornerRadiusRange.contains(OverlayAppearancePreferences.default.cornerRadius)
        )
    }

    @MainActor
    @Test("The editor renders with and without a custom accent option")
    func editorRenders() {
        for allowsCustom in [false, true] {
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of: OverlayAppearanceEditor(
                        appearance: .constant(.default),
                        allowsCustomAccent: allowsCustom,
                        onPickCustomAccent: allowsCustom ? {} : nil
                    ),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.height > 0)
            }
        }
    }
}
