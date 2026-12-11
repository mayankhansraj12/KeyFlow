import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

@Suite("Design system tokens")
struct DesignSystemTokenTests {
    @Test("Spacing and radius scales strictly increase")
    func scalesIncrease() {
        let spacing = [
            KFSpacing.xxs, KFSpacing.xs, KFSpacing.s, KFSpacing.m, KFSpacing.l, KFSpacing.xl, KFSpacing.xxl,
            KFSpacing.xxxl,
        ]
        #expect(zip(spacing, spacing.dropFirst()).allSatisfy { $0 < $1 })
        let radii = [KFRadius.chip, KFRadius.control, KFRadius.tile, KFRadius.card, KFRadius.stage]
        #expect(zip(radii, radii.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test("Layout keeps the sidebar ideal within its bounds and pages narrower than Studio")
    func layoutIsConsistent() {
        #expect(KFLayout.sidebarMin < KFLayout.sidebarIdeal)
        #expect(KFLayout.sidebarIdeal < KFLayout.sidebarMax)
        #expect(KFLayout.pageMaxWidth < KFLayout.studioPageMaxWidth)
        #expect(KFLayout.rowMinHeight >= 40)
    }

    @Test("Every status tone uses a distinct symbol that exists on macOS 15")
    func toneSymbolsResolve() {
        let symbols = KFStatusTone.allCases.map(\.symbol)
        #expect(Set(symbols).count == KFStatusTone.allCases.count)
        for symbol in symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }

    @Test("Motion is skipped when Reduce Motion is on")
    func motionRespectsReduceMotion() {
        #expect(KFMotion.animation(reduceMotion: true) == nil)
        #expect(KFMotion.animation(reduceMotion: false) != nil)
    }

    @Test("Tinted callouts are stronger with Increase Contrast")
    func tintFollowsContrast() {
        #expect(KFSurface.tint(.caution, contrast: .standard) != KFSurface.tint(.caution, contrast: .increased))
    }

    @MainActor
    @Test("A card renders in light and dark appearance")
    func cardRenders() {
        for variant in renderVariants {
            let size = renderedFittingSize(
                of: Text("Card").padding().kfCard(),
                size: variant.size,
                appearance: variant.appearance
            )
            #expect(size.height > 0)
        }
    }
}
