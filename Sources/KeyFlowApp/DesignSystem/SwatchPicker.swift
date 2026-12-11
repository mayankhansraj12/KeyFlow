import SwiftUI

/// One choice in a swatch picker: a name for VoiceOver and the colour shown.
struct KFSwatch<Value: Hashable>: Identifiable {
    let value: Value
    let name: String
    let color: Color

    var id: Value { value }
}

/// A row of colour swatches; each is a button that names its colour and marks
/// the current choice as selected.
struct SwatchPicker<Value: Hashable>: View {
    enum Shape {
        case circle
        case roundedSquare
    }

    let items: [KFSwatch<Value>]
    @Binding var selection: Value?
    var shape: Shape = .circle

    var body: some View {
        HStack(spacing: KFSpacing.s) {
            ForEach(items) { item in
                let isSelected = selection == item.value
                Button {
                    selection = item.value
                } label: {
                    swatch(item.color)
                        .frame(width: 22, height: 22)
                        .padding(3)
                        .overlay(ring(isSelected: isSelected))
                }
                .buttonStyle(.plain)
                .help(item.name)
                .accessibilityLabel(item.name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private func swatch(_ color: Color) -> some View {
        switch shape {
        case .circle:
            Circle().fill(color).overlay(Circle().strokeBorder(KFSurface.cardStroke))
        case .roundedSquare:
            RoundedRectangle(cornerRadius: KFRadius.control, style: .continuous)
                .fill(color)
                .overlay(
                    RoundedRectangle(cornerRadius: KFRadius.control, style: .continuous)
                        .strokeBorder(KFSurface.cardStroke)
                )
        }
    }

    @ViewBuilder
    private func ring(isSelected: Bool) -> some View {
        if isSelected {
            switch shape {
            case .circle:
                Circle().strokeBorder(Color.accentColor, lineWidth: 2)
            case .roundedSquare:
                RoundedRectangle(cornerRadius: KFRadius.tile, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
    }
}
