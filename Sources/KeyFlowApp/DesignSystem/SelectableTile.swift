import SwiftUI

/// A button style for picking one of several visual options. The selected
/// option gets an accent ring and the selected accessibility trait.
struct KFSelectableTileStyle: ButtonStyle {
    let isSelected: Bool
    var cornerRadius: CGFloat = KFRadius.tile

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .padding(KFSpacing.s)
            .background(KFSurface.card, in: shape)
            .overlay(
                shape.strokeBorder(
                    isSelected ? Color.accentColor : KFSurface.cardStroke,
                    lineWidth: isSelected ? 2 : 1
                )
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(shape)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
