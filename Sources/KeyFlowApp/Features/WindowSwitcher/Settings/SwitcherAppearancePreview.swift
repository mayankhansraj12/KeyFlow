import AppKit
import KeyFlowCore
import SwiftUI

/// A mock of the switcher overlay that previews layout and appearance settings.
struct SwitcherAppearancePreview: View {
    let preferences: WindowSwitcherPreferences
    let appearance: OverlayAppearancePreferences

    private var cardSize: CGSize {
        switch preferences.cardSize {
        case .compact: CGSize(width: 170, height: 112)
        case .balanced: CGSize(width: 194, height: 128)
        case .large: CGSize(width: 218, height: 142)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .foregroundStyle(appearance.swiftUIAccentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Live Overlay Preview")
                        .font(.callout.weight(.semibold))
                    Text("Uses the exact appearance settings below")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Label("Move in any direction", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            Divider()

            GeometryReader { proxy in
                let horizontalPadding: CGFloat = 18
                let spacing: CGFloat = 12
                let availableCardWidth = max(
                    80,
                    (proxy.size.width - horizontalPadding * 2 - spacing * 2) / 3
                )
                let resolvedCardSize = CGSize(
                    width: min(cardSize.width, availableCardWidth),
                    height: cardSize.height
                )

                ZStack {
                    LinearGradient(
                        colors: [
                            appearance.swiftUIAccentColor.opacity(0.08),
                            Color.primary.opacity(0.025),
                            Color.clear,
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    HStack(spacing: spacing) {
                        previewCard(.notes, size: resolvedCardSize)
                        previewCard(.browser, size: resolvedCardSize, selected: true)
                        previewCard(.editor, size: resolvedCardSize)
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, 14)
                }
            }
            .frame(height: 180)
        }
        .background {
            let shape = RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous)
            ZStack {
                if appearance.surfaceStyle == .frosted {
                    shape.fill(.ultraThickMaterial)
                        .opacity(appearance.backgroundOpacity)
                    shape.fill(
                        appearance.swiftUIBackgroundColor.opacity(
                            appearance.backgroundOpacity * 0.34
                        )
                    )
                } else {
                    shape.fill(
                        appearance.swiftUIBackgroundColor.opacity(appearance.backgroundOpacity)
                    )
                }
            }
        }
        .overlay {
            if appearance.showsBorder {
                RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
        .preferredColorScheme(appearance.preferredColorScheme)
        .animation(.easeInOut(duration: 0.18), value: preferences)
    }

    private func previewCard(_ kind: MockWindowKind, size: CGSize, selected: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if preferences.showApplicationIcons || preferences.showWindowTitles {
                HStack(spacing: 7) {
                    if preferences.showApplicationIcons {
                        Image(systemName: kind.symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(kind.tint, in: RoundedRectangle(cornerRadius: 5))
                    }
                    if preferences.showWindowTitles {
                        Text(kind.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .frame(height: 20)
            }

            previewContent(kind)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .padding(10)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(
            appearance.swiftUIBackgroundColor.opacity(0.34),
            in: RoundedRectangle(cornerRadius: min(16, appearance.cornerRadius * 0.75), style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: min(16, appearance.cornerRadius * 0.75), style: .continuous)
                .stroke(
                    selected ? appearance.swiftUIAccentColor : Color.primary.opacity(0.06),
                    lineWidth: selected ? 4 : 1
                )
        }
        .shadow(
            color: selected ? appearance.swiftUIAccentColor.opacity(0.25) : .black.opacity(0.07),
            radius: selected ? 10 : 4,
            y: 2
        )
    }

    @ViewBuilder
    private func previewContent(_ kind: MockWindowKind) -> some View {
        switch preferences.previewStyle {
        case .fullWindow:
            ZStack {
                if preferences.usePreviewBackdrop {
                    kind.tint.opacity(0.12)
                } else {
                    Color.black.opacity(0.22)
                }
                MockWindowContent(kind: kind)
                    .aspectRatio(1.65, contentMode: .fit)
                    .padding(7)
                    .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
            }
        case .edgeToEdge:
            MockWindowContent(kind: kind)
        }
    }
}
