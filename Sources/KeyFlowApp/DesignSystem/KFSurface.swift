import AppKit
import SwiftUI

/// Fills and strokes for cards, preview stages, and tinted callouts. Pages
/// never set a window background; these sit on the system's materials.
enum KFSurface {
    static let card = Color(nsColor: .quaternarySystemFill)
    static let cardStroke = Color(nsColor: .separatorColor)
    static let stage = Color(nsColor: .underPageBackgroundColor)

    /// A tone's color as a quiet background, stronger with Increase Contrast.
    static func tint(_ tone: KFStatusTone, contrast: ColorSchemeContrast) -> Color {
        tone.color.opacity(contrast == .increased ? 0.22 : 0.12)
    }
}

private struct KFCardModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: KFRadius.card, style: .continuous)
        content
            .background(KFSurface.card, in: shape)
            .overlay(
                shape.strokeBorder(
                    contrast == .increased ? Color.primary.opacity(0.35) : KFSurface.cardStroke,
                    lineWidth: 1
                )
            )
    }
}

extension View {
    /// The one card treatment: continuous rounded rectangle, fill, and stroke.
    func kfCard() -> some View {
        modifier(KFCardModifier())
    }
}
