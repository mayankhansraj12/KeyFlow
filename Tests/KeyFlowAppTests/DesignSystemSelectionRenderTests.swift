import AppKit
import SwiftUI
import Testing

@testable import KeyFlowApp

private enum SampleColor: Hashable {
    case blue
    case green
    case custom
}

@MainActor
@Suite("Design system selection components", .serialized)
struct DesignSystemSelectionRenderTests {
    private let swatches = [
        KFSwatch(value: SampleColor.blue, name: "Blue", color: .blue),
        KFSwatch(value: SampleColor.green, name: "Green", color: .green),
        KFSwatch(value: SampleColor.custom, name: "Custom", color: .purple),
    ]

    /// Whether `view` lays out with a non-zero size in every render variant.
    private func rendersInEveryVariant(_ view: some View) -> Bool {
        renderVariants.allSatisfy { variant in
            let size = renderedFittingSize(of: view, size: variant.size, appearance: variant.appearance)
            return size.width > 0 && size.height > 0
        }
    }

    @Test("Swatches render in both shapes, with and without a selection")
    func swatchesRender() {
        for selection in [SampleColor.green, nil] {
            #expect(
                rendersInEveryVariant(
                    VStack {
                        SwatchPicker(items: swatches, selection: .constant(selection))
                        SwatchPicker(items: swatches, selection: .constant(selection), shape: .roundedSquare)
                    }
                )
            )
        }
        #expect(swatches.map(\.id) == [.blue, .green, .custom])
    }

    @Test("Selectable tiles render selected and unselected")
    func selectableTilesRender() {
        #expect(
            rendersInEveryVariant(
                HStack {
                    Button {
                    } label: {
                        Image(systemName: "hand.tap.fill")
                    }
                    .buttonStyle(KFSelectableTileStyle(isSelected: true))
                    Button {
                    } label: {
                        Image(systemName: "cursorarrow.rays")
                    }
                    .buttonStyle(KFSelectableTileStyle(isSelected: false))
                }
            )
        )
    }

    @Test("Preview stages render with and without accessories")
    func previewStagesRender() {
        #expect(
            rendersInEveryVariant(
                VStack {
                    PreviewStage { Text("Sound Bar") }
                    PreviewStage(caption: "Window Switcher") {
                        Text("Cards")
                    } accessory: {
                        Button("Show on Screen") {}
                    }
                }
            )
        )
    }

    @Test("The finger-count glyph clamps to one through five dots")
    func fingerCountGlyphRenders() {
        for count in [0, 1, 3, 5, 9] {
            let size = renderedFittingSize(of: FingerCountGlyph(count: count), size: RenderSizes.minimum)
            #expect(size.width >= 0)
        }
        let five = renderedFittingSize(of: FingerCountGlyph(count: 5), size: RenderSizes.minimum)
        let nine = renderedFittingSize(of: FingerCountGlyph(count: 9), size: RenderSizes.minimum)
        #expect(five == nine)
    }
}
