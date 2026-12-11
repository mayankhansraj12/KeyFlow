import SwiftUI

/// The accent motif: a symbol on a softly tinted rounded square. Used only in
/// feature headers, Overview cards, onboarding, and inspector headers.
struct IconTile: View {
    enum Size {
        case small
        case medium
        case large

        var side: CGFloat {
            switch self {
            case .small: 24
            case .medium: 32
            case .large: 44
            }
        }

        var radius: CGFloat {
            switch self {
            case .small: KFRadius.control
            case .medium: KFRadius.tile
            case .large: KFRadius.card
            }
        }

        var font: Font {
            switch self {
            case .small: .callout
            case .medium: .title3
            case .large: .title
            }
        }
    }

    @Environment(\.colorSchemeContrast) private var contrast
    let systemImage: String
    var size: Size = .medium
    var tone: KFStatusTone = .info

    var body: some View {
        Image(systemName: systemImage)
            .font(size.font)
            .foregroundStyle(tone.color)
            .frame(width: size.side, height: size.side)
            .background(
                KFSurface.tint(tone, contrast: contrast),
                in: RoundedRectangle(cornerRadius: size.radius, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}
